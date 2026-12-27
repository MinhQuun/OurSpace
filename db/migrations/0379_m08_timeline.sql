-- M08 D02–06. Resolve the current M10 pair and M05 dates for pickers.
CREATE FUNCTION app_internal.m08_context(p_session text) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object('actor',actor,'partner',(
    SELECT partner_id FROM app_internal.m08_partner(actor)
    WHERE app_internal.m08_reveal_policy(space_id)='Allowed'
  ),'anniversaries',coalesce((
    SELECT jsonb_agg(jsonb_build_object('id',id,'name',name,'day',original_date,'elapsed',days_elapsed)
      ORDER BY original_date,id) FROM app_internal.list_anniversaries(p_session)
  ),'[]'::jsonb)) FROM (SELECT app_internal.session_actor(p_session) actor) me WHERE actor IS NOT NULL
$$;

-- A stable (day, id) cursor also works when several imports share a day.
-- No private result can contribute to a page, a count or the next cursor.
CREATE FUNCTION app_internal.m08_timeline(p_session text,p_day date,p_after uuid,p_query text,
  p_month text,p_kind text,p_ascending boolean,p_detail uuid)
RETURNS SETOF jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  WITH visible AS (
    SELECT m.id,m.occurred_on AS day,m.title,m.body story,'moment' kind,
      to_jsonb(m)-'space_id' AS data
    FROM special_moments.moments m
    WHERE app_internal.can_read_resource(p_session,m.id)
      AND (p_kind IN ('gallery','all','moment') OR m.state=p_kind)
      AND (p_kind NOT IN ('all','moment') OR m.state='published')
    UNION ALL
    SELECT s.id,coalesce(s.occurred_on,s.anniversary_date),s.title,s.description,'milestone',to_jsonb(s)
    FROM app_internal.list_milestones(p_session) s
    WHERE p_kind IN ('all','milestone') AND s.state='published'
  ), page AS (
    SELECT * FROM visible v
    WHERE v.day IS NOT NULL AND (p_detail IS NULL OR v.id=p_detail)
      AND (p_month='' OR left(v.day::text,length(p_month))=p_month)
      AND (p_query='' OR strpos(lower(v.title||' '||v.story),lower(p_query))>0)
      AND (p_after IS NULL OR CASE WHEN p_ascending THEN (v.day,v.id)>(p_day,p_after)
        ELSE (v.day,v.id)<(p_day,p_after) END)
    ORDER BY CASE WHEN p_ascending THEN v.day END,CASE WHEN p_ascending THEN v.id END,
      v.day DESC,v.id DESC LIMIT 13
  )
  SELECT v.data||jsonb_build_object('day',v.day,'kind',v.kind,'role',app_internal.m08_role(p_session,v.id),
    'shared',EXISTS(SELECT FROM account_platform.resource_grants g WHERE g.resource_id=v.id
      AND g.revoked_at IS NULL AND app_internal.m08_reveal_policy(g.space_id)='Allowed'))
  FROM page v
  ORDER BY CASE WHEN p_ascending THEN v.day END,CASE WHEN p_ascending THEN v.id END,
    v.day DESC,v.id DESC
$$;

CREATE FUNCTION app_internal.m08_share_moment(p_session text,p_command uuid,p_id uuid,
  p_expected bigint,p_role text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(p_session); target uuid; partner uuid;
  request_key text; prior app_internal.command_receipts%ROWTYPE; current_rev bigint;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_role IS NULL OR p_role NOT IN ('viewer','editor','private') THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  SELECT version INTO current_rev FROM special_moments.moments WHERE id=p_id AND owner_id=actor FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  PERFORM app_internal.m08_lock_access(p_session,p_id,true);
  request_key:=encode(sha256(convert_to(jsonb_build_array(p_id,p_expected,p_role)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'moment.share' OR prior.request_hash<>request_key THEN
      RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
    END IF;
    RETURN p_id;
  END IF;
  IF current_rev IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
  IF p_role<>'private' THEN
    SELECT space_id,partner_id INTO target,partner FROM app_internal.m08_partner(actor);
    IF target IS NULL OR NOT app_internal.m08_lock_pair(target) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE='42501';
    END IF;
  END IF;
  UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
    WHERE resource_id=p_id AND revoked_at IS NULL;
  IF target IS NOT NULL THEN
    INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
    VALUES(gen_random_uuid(),p_id,actor,partner,target,p_role);
  END IF;
  UPDATE special_moments.moments SET space_id=target,version=version+1,updated_at=clock_timestamp()
    WHERE id=p_id;
  UPDATE account_platform.resources SET version=version+1 WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','moment.share',request_key,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'moment.share.'||p_role,p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.m08_write_perspective(p_session text,p_command uuid,p_moment uuid,p_body text,p_expected bigint)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; existing special_moments.moment_perspectives%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_moment IS NULL OR p_expected IS NULL OR p_expected<0 OR nullif(btrim(p_body),'') IS NULL OR length(p_body)>20000
    OR NOT app_internal.m08_can_read_moment(p_session,p_moment) THEN
    RAISE EXCEPTION 'invalid perspective' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_moment,p_body,p_expected)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'moment.perspective' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'perspective command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  PERFORM app_internal.m08_lock_access(p_session,p_moment,false);
  SELECT * INTO existing FROM special_moments.moment_perspectives WHERE moment_id=p_moment AND author_id=actor;
  IF coalesce(existing.version,0)<>p_expected THEN
    RAISE EXCEPTION 'perspective changed' USING ERRCODE='40001';
  END IF;
  INSERT INTO special_moments.moment_perspectives(moment_id,author_id,body,version)
    VALUES(p_moment,actor,p_body,1)
    ON CONFLICT (moment_id,author_id) DO UPDATE
      SET body=EXCLUDED.body,version=special_moments.moment_perspectives.version+1,updated_at=clock_timestamp();
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','moment.perspective',fingerprint,p_moment);
  PERFORM app_internal.m08_audit(actor,p_command,'moment.perspective',p_moment);
  RETURN p_moment;
END $$;

-- A replacement partner must never inherit the former partner's words.
CREATE OR REPLACE FUNCTION app_internal.list_moment_perspectives(p_session text,p_moment uuid)
RETURNS TABLE(moment_id uuid,author_id uuid,body text,version bigint,updated_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT p.moment_id,p.author_id,p.body,p.version,p.updated_at
  FROM special_moments.moment_perspectives p
  JOIN special_moments.moments m ON m.id=p.moment_id
  WHERE p.moment_id=p_moment AND app_internal.m08_can_read_moment(p_session,p_moment)
    AND (p.author_id IN (m.owner_id,app_internal.session_actor(p_session))
         OR m.owner_id=app_internal.session_actor(p_session))
  ORDER BY p.created_at,p.author_id
$$;

CREATE FUNCTION app_internal.m08_edit_milestone(p_session text,p_command uuid,p_id uuid,p_title text,
  p_description text,p_state text,p_expected_version bigint,p_day date,p_source uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item special_moments.milestones%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_expected_version IS NULL OR p_expected_version<1
    OR NOT app_internal.m08_can_edit(p_session,p_id)
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 160
    OR coalesce(length(p_description),0)>12000 OR p_state NOT IN ('draft','published','archived') THEN
    RAISE EXCEPTION 'invalid milestone update' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),coalesce(p_description,''),
    p_state,p_expected_version,p_day,p_source)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'milestone.edit' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'milestone command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.milestones WHERE id=p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  PERFORM app_internal.m08_lock_access(p_session,p_id,true);
  IF (p_day IS NULL)=(p_source IS NULL) THEN
    RAISE EXCEPTION 'choose one date' USING ERRCODE='22023';
  END IF;
  IF p_source IS NOT NULL THEN
    PERFORM FROM account_platform.resources WHERE id=p_source AND module='M05' AND kind='anniversary'
      AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session,p_source) THEN
      RAISE EXCEPTION 'source unavailable' USING ERRCODE='42501';
    END IF;
  END IF;
  IF item.version<>p_expected_version THEN RAISE EXCEPTION 'milestone conflict' USING ERRCODE='40001'; END IF;
  UPDATE special_moments.milestones
    SET occurred_on=p_day,anniversary_id=p_source,title=btrim(p_title),description=coalesce(p_description,''),state=p_state,
        archived_at=CASE WHEN p_state='archived' THEN coalesce(archived_at,clock_timestamp()) ELSE NULL END,
        updated_at=clock_timestamp(),version=version+1
    WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','milestone.edit',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'milestone.edit',p_id);
  RETURN p_id;
END $$;

REVOKE ALL ON FUNCTION
    app_internal.m08_context(text),
    app_internal.m08_timeline(text,date,uuid,text,text,text,boolean,uuid),
    app_internal.m08_share_moment(text,uuid,uuid,bigint,text),
    app_internal.m08_write_perspective(text,uuid,uuid,text,bigint),
    app_internal.m08_edit_milestone(text,uuid,uuid,text,text,text,bigint,date,uuid) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.add_moment_perspective(text,uuid,uuid,text)
      FROM ourspace_runtime;
  END IF;
END $$;
