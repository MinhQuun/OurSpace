-- M08 SM-09/10. Attach references while drafting, under the same letter
-- lock as Send. Editing the list invalidates an older preview/version.
CREATE OR REPLACE FUNCTION app_internal.m08_link_target(h text,p_id uuid,k text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS(SELECT FROM account_platform.resources r
    WHERE r.id=p_id AND r.owner_id=app_internal.session_actor(h)
      AND r.deleted_at IS NULL AND r.module='M08' AND r.access_mode='standard'
      AND CASE r.kind
        WHEN 'surprise' THEN k IN ('goal','task','expense','place','trip','activity','media')
          AND EXISTS(SELECT FROM special_moments.secret_surprises s WHERE s.id=p_id
            AND s.state IN ('draft','preparing','scheduled') AND app_internal.m08_reveal_policy(s.space_id)='Allowed')
        WHEN 'letter' THEN k IN ('media','moment') AND EXISTS(
          SELECT FROM special_moments.love_letters l WHERE l.id=p_id AND l.state='draft')
        WHEN 'milestone' THEN k NOT IN ('task','expense')
        WHEN 'moment' THEN k NOT IN ('moment','task')
        ELSE false END)
$$;

CREATE OR REPLACE FUNCTION app_internal.m08_story_links(h text,p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE target account_platform.resources%ROWTYPE; actor uuid:=app_internal.session_actor(h);
BEGIN
  SELECT * INTO target FROM account_platform.resources r WHERE r.id=p_id AND r.module='M08'
    AND r.kind IN ('moment','milestone','surprise','letter') AND r.deleted_at IS NULL;
  IF NOT FOUND OR actor IS NULL OR NOT app_internal.can_read_resource(h,p_id)
    OR (target.kind='surprise' AND actor<>target.owner_id) THEN RETURN NULL; END IF;
  IF target.kind='letter' AND actor<>target.owner_id AND NOT EXISTS (
    SELECT FROM special_moments.letter_recipient_state s
      JOIN special_moments.love_letters l ON s.letter_id=l.id
    WHERE s.letter_id=p_id AND s.recipient_id=actor AND s.opened_at IS NOT NULL
      AND l.state='delivered' AND app_internal.m08_reveal_policy(l.space_id)='Allowed'
  ) THEN RETURN NULL; END IF;
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('kind',l.kind,'id',src.id,
    'ref',CASE WHEN actor=target.owner_id THEN l.link_id END,
    'label',src.label,'preview',coalesce(src.preview,false)) ORDER BY l.created_at,l.source_id),'[]')
    FROM special_moments.story_links l
      LEFT JOIN LATERAL app_internal.m08_source_rows(h,l.kind,l.source_id) src ON true
    WHERE l.story_id=p_id AND (src.id IS NOT NULL OR actor=target.owner_id));
END $$;

CREATE OR REPLACE FUNCTION app_internal.m08_change_link(h text,cmd uuid,p_id uuid,k text,source uuid,attach boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); request_key text;
  prior app_internal.command_receipts%ROWTYPE;
BEGIN
  IF actor IS NULL OR cmd IS NULL OR source IS NULL OR attach IS NULL OR k IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||cmd::text,0));
  PERFORM FROM special_moments.love_letters WHERE id=p_id FOR UPDATE;
  PERFORM FROM special_moments.secret_surprises WHERE id=p_id FOR UPDATE;
  PERFORM FROM account_platform.resources WHERE id=p_id AND owner_id=actor FOR UPDATE;
  IF NOT app_internal.m08_link_target(h,p_id,k) THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  request_key:=encode(sha256(convert_to(jsonb_build_array(p_id,k,source,attach)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.action<>'story.link' OR prior.module<>'M08' OR prior.request_hash<>request_key THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF attach THEN
    IF NOT EXISTS(SELECT FROM app_internal.m08_source_rows(h,k,source)) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE='42501';
    END IF;
    INSERT INTO special_moments.story_links(story_id,kind,source_id)
      VALUES(p_id,k,source) ON CONFLICT DO NOTHING;
  ELSE
    DELETE FROM special_moments.story_links WHERE story_id=p_id AND kind=k AND link_id=source;
  END IF;
  IF FOUND THEN
    UPDATE special_moments.love_letters SET version=version+1,updated_at=clock_timestamp()
    WHERE id=p_id AND state='draft';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M08','story.link',request_key,p_id);
  PERFORM app_internal.m08_audit(actor,cmd,CASE WHEN attach THEN 'story.attach' ELSE 'story.detach' END,p_id);
  RETURN p_id;
END $$;

CREATE OR REPLACE FUNCTION app_internal.m08_letter_action(p_session text,p_command uuid,p_id uuid,
  p_action text,p_recipient uuid,p_version bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(p_session); item special_moments.love_letters;
  prior app_internal.command_receipts; fingerprint text; target uuid; result text;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_action IS NULL
    OR p_action NOT IN ('send','retry','archive','unschedule') OR p_version IS NULL THEN
    RAISE EXCEPTION 'invalid letter action' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,p_action,p_recipient,p_version)::text,'UTF8')),'hex');
  SELECT * INTO item FROM special_moments.love_letters WHERE id=p_id FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_session,p_id)
     OR (p_action='archive' AND (item.recipient_id IS DISTINCT FROM actor OR item.state<>'delivered'))
     OR (p_action<>'archive' AND item.author_id<>actor) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'letter.'||p_action OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='40001';
    END IF;
    RETURN jsonb_build_object('id',p_id,'state',item.state,'replay',true);
  END IF;
  IF item.version<>p_version THEN RAISE EXCEPTION 'stale' USING ERRCODE='40001'; END IF;
  IF p_action='archive' THEN
    UPDATE special_moments.letter_recipient_state SET archived_at=coalesce(archived_at,clock_timestamp())
      WHERE letter_id=p_id AND recipient_id=actor;
    IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  ELSIF p_action='unschedule' THEN
    IF item.state<>'scheduled' OR item.scheduled_at<=app_internal.m08_now()
       OR app_internal.lock_active_space_write(p_session,item.space_id) IS DISTINCT FROM actor
       OR app_internal.m08_member_space(actor,item.recipient_id) IS DISTINCT FROM item.space_id THEN
       RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
    END IF;
    UPDATE special_moments.love_letters SET state='draft',scheduled_at=NULL,timezone=NULL,
      recipient_id=NULL,space_id=NULL,version=version+1,updated_at=clock_timestamp() WHERE id=p_id;
  ELSE
    IF p_action='retry' THEN
      IF item.state<>'failed' THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
      p_recipient:=item.recipient_id;
    ELSIF item.state<>'draft' THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
    END IF;
    target:=app_internal.m08_member_space(actor,p_recipient);
    IF target IS NULL OR (p_action='retry' AND target IS DISTINCT FROM item.space_id)
      OR app_internal.lock_active_space_write(p_session,target) IS DISTINCT FROM actor THEN
      RAISE EXCEPTION 'denied' USING ERRCODE='42501';
    END IF;
    UPDATE special_moments.love_letters SET recipient_id=p_recipient,space_id=target,
      scheduled_at=app_internal.m08_now(),timezone='UTC',state='scheduled',
      version=version+1,updated_at=clock_timestamp() WHERE id=p_id;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','letter.'||p_action,fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'letter.'||p_action,p_id);
  IF p_action IN ('send','retry') THEN PERFORM app_internal.m08_run_letters(actor,p_id); END IF;
  SELECT state INTO result FROM special_moments.love_letters WHERE id=p_id;
  RETURN jsonb_build_object('id',p_id,'state',result);
END $$;

-- Keep the explicit open and the current projection in one transaction.
CREATE FUNCTION app_internal.m08_read_mail(h text,cmd uuid,p_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE result jsonb;
BEGIN
  result:=app_internal.open_letter(h,cmd,p_id);
  RETURN result||jsonb_build_object('sources',app_internal.m08_story_links(h,p_id));
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_read_mail(text,uuid,uuid) FROM PUBLIC;
