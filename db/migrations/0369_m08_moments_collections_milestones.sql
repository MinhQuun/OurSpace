-- M08 Stage 11: Moments, perspectives, collections, milestones and standard
-- M08 lifecycle RPCs. Privacy is enforced in the database, not the UI.

CREATE FUNCTION app_internal.m08_partner(p_actor uuid)
RETURNS TABLE(space_id uuid, partner_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT s.id, other.account_id
  FROM account_platform.couple_spaces s
  JOIN account_platform.couple_memberships mine ON mine.space_id=s.id AND mine.account_id=p_actor
  JOIN account_platform.couple_memberships other ON other.space_id=s.id AND other.account_id<>p_actor
  JOIN account_platform.accounts a ON a.id=p_actor AND a.state='active'
  JOIN account_platform.accounts b ON b.id=other.account_id AND b.state='active'
  WHERE s.state='active'
  ORDER BY s.created_at LIMIT 1
$$;

CREATE FUNCTION app_internal.m08_notify(p_recipient uuid,p_space uuid,p_type text,p_source uuid,
  p_title text,p_link text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF p_recipient IS NULL OR NOT EXISTS(SELECT 1 FROM account_platform.accounts WHERE id=p_recipient AND state='active') THEN
    RETURN;
  END IF;
  INSERT INTO account_platform.notifications(recipient_id,space_id,notification_type,source_module,source_id,
    title_key,link_href,dedup_key)
  VALUES(p_recipient,p_space,p_type,'M08',p_source,p_title,p_link,
    'm08:'||p_type||':'||p_source::text||':'||extract(epoch FROM clock_timestamp())::bigint::text)
  ON CONFLICT DO NOTHING;
END $$;

CREATE FUNCTION app_internal.m08_audit(p_actor uuid,p_command uuid,p_action text,p_resource uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
  VALUES(gen_random_uuid(),p_actor,p_command,'M08',p_action,p_resource)
$$;

CREATE FUNCTION app_internal.m08_standard_resource_owner(p_session text,p_resource uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS(SELECT 1 FROM account_platform.resources r
    WHERE r.id=p_resource AND r.module='M08' AND r.owner_id=app_internal.session_actor(p_session)
      AND r.deleted_at IS NULL)
$$;

-- ---------------------------------------------------------------------------
-- Moments and per-author perspectives.
-- ---------------------------------------------------------------------------
CREATE FUNCTION app_internal.create_moment(p_session text,p_command uuid,p_id uuid,p_title text,
  p_body text,p_occurred_on date,p_occurred_time time without time zone,p_timezone text,
  p_state text,p_shared boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  pair record; target_space uuid; target_partner uuid;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_occurred_on IS NULL
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 160
    OR coalesce(length(p_body),0)>20000 OR p_state NOT IN ('draft','published')
    OR (p_timezone IS NOT NULL AND (p_occurred_time IS NULL OR NOT EXISTS(
      SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone))) THEN
    RAISE EXCEPTION 'invalid moment' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),coalesce(p_body,''),
    p_occurred_on,p_occurred_time,p_timezone,p_state,coalesce(p_shared,false))::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'moment.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'moment command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF coalesce(p_shared,false) THEN
    SELECT * INTO pair FROM app_internal.m08_partner(actor);
    IF NOT FOUND THEN RAISE EXCEPTION 'shared moment denied' USING ERRCODE='42501'; END IF;
    target_space:=pair.space_id; target_partner:=pair.partner_id;
  END IF;
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(p_id,'M08','moment',actor,'standard');
  INSERT INTO special_moments.moments(id,owner_id,space_id,title,body,occurred_on,occurred_time,timezone,state)
    VALUES(p_id,actor,target_space,btrim(p_title),coalesce(p_body,''),p_occurred_on,p_occurred_time,p_timezone,p_state);
  IF target_partner IS NOT NULL THEN
    INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
      VALUES(gen_random_uuid(),p_id,actor,target_partner,target_space,'viewer');
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','moment.create',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'moment.create',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.update_moment(p_session text,p_command uuid,p_id uuid,p_title text,
  p_body text,p_occurred_on date,p_occurred_time time without time zone,p_timezone text,
  p_state text,p_expected_version bigint)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item special_moments.moments%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_expected_version IS NULL OR p_expected_version<1
    OR NOT app_internal.m08_can_edit(p_session,p_id)
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR coalesce(length(p_body),0)>20000
    OR p_occurred_on IS NULL OR p_state NOT IN ('draft','published','archived')
    OR (p_state='archived' AND p_expected_version IS NULL)
    OR (p_timezone IS NOT NULL AND (p_occurred_time IS NULL OR NOT EXISTS(
      SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone))) THEN
    RAISE EXCEPTION 'invalid moment update' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),coalesce(p_body,''),
    p_occurred_on,p_occurred_time,p_timezone,p_state,p_expected_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'moment.update' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'moment command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.moments WHERE id=p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF item.space_id IS NOT NULL AND app_internal.lock_active_space_write(p_session,item.space_id) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  IF item.version<>p_expected_version THEN RAISE EXCEPTION 'moment conflict' USING ERRCODE='40001'; END IF;
  UPDATE special_moments.moments
    SET title=btrim(p_title),body=coalesce(p_body,''),occurred_on=p_occurred_on,
        occurred_time=p_occurred_time,timezone=p_timezone,state=p_state,
        archived_at=CASE WHEN p_state='archived' THEN coalesce(archived_at,clock_timestamp()) ELSE NULL END,
        updated_at=clock_timestamp(),version=version+1
    WHERE id=p_id;
  UPDATE account_platform.resources SET version=version+1 WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','moment.update',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'moment.update',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.m08_can_read_moment(p_session text,p_moment uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS(SELECT 1 FROM special_moments.moments m
    JOIN account_platform.resources r ON r.id=m.id AND r.deleted_at IS NULL
    WHERE m.id=p_moment AND (
      m.owner_id=app_internal.session_actor(p_session)
      OR app_internal.can_read_resource(p_session,m.id)))
$$;

CREATE FUNCTION app_internal.list_moments(p_session text,p_include_archived boolean DEFAULT true)
RETURNS TABLE(id uuid,owner_id uuid,title text,body text,occurred_on date,
  occurred_time time without time zone,timezone text,state text,shared boolean,version bigint,
  created_at timestamptz,updated_at timestamptz,perspective_count bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT m.id,m.owner_id,m.title,m.body,m.occurred_on,m.occurred_time,m.timezone,m.state,
    m.space_id IS NOT NULL,m.version,m.created_at,m.updated_at,
    (SELECT count(*) FROM special_moments.moment_perspectives p WHERE p.moment_id=m.id)
  FROM special_moments.moments m
  JOIN account_platform.resources r ON r.id=m.id AND r.deleted_at IS NULL
  WHERE (m.owner_id=app_internal.session_actor(p_session)
     OR app_internal.can_read_resource(p_session,m.id))
  AND (coalesce(p_include_archived,true) OR m.state<>'archived')
  ORDER BY m.occurred_on DESC,m.created_at DESC,m.id DESC
$$;

CREATE FUNCTION app_internal.add_moment_perspective(p_session text,p_command uuid,p_moment uuid,p_body text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; existing special_moments.moment_perspectives%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_moment IS NULL OR p_body IS NULL OR length(p_body)>20000
    OR NOT app_internal.m08_can_read_moment(p_session,p_moment) THEN
    RAISE EXCEPTION 'invalid perspective' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_moment,p_body)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'moment.perspective' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'perspective command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO existing FROM special_moments.moment_perspectives WHERE moment_id=p_moment AND author_id=actor;
  INSERT INTO special_moments.moment_perspectives(moment_id,author_id,body,version)
    VALUES(p_moment,actor,p_body,1)
    ON CONFLICT (moment_id,author_id) DO UPDATE
      SET body=EXCLUDED.body,version=special_moments.moment_perspectives.version+1,updated_at=clock_timestamp();
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','moment.perspective',fingerprint,p_moment);
  PERFORM app_internal.m08_audit(actor,p_command,'moment.perspective',p_moment);
  RETURN p_moment;
END $$;

CREATE FUNCTION app_internal.list_moment_perspectives(p_session text,p_moment uuid)
RETURNS TABLE(moment_id uuid,author_id uuid,body text,version bigint,updated_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT p.moment_id,p.author_id,p.body,p.version,p.updated_at
  FROM special_moments.moment_perspectives p
  WHERE p.moment_id=p_moment AND app_internal.m08_can_read_moment(p_session,p_moment)
  ORDER BY p.created_at,p.author_id
$$;

-- ---------------------------------------------------------------------------
-- Collections and memberships.
-- ---------------------------------------------------------------------------
CREATE FUNCTION app_internal.create_collection(p_session text,p_command uuid,p_id uuid,p_title text,
  p_description text,p_shared boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  pair record; target_space uuid; target_partner uuid;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_title IS NULL
    OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR coalesce(length(p_description),0)>4000 THEN
    RAISE EXCEPTION 'invalid collection' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),coalesce(p_description,''),
    coalesce(p_shared,false))::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'collection.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'collection command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF coalesce(p_shared,false) THEN
    SELECT * INTO pair FROM app_internal.m08_partner(actor);
    IF NOT FOUND THEN RAISE EXCEPTION 'shared collection denied' USING ERRCODE='42501'; END IF;
    target_space:=pair.space_id; target_partner:=pair.partner_id;
  END IF;
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(p_id,'M08','collection',actor,'standard');
  INSERT INTO special_moments.collections(id,owner_id,space_id,title,description)
    VALUES(p_id,actor,target_space,btrim(p_title),coalesce(p_description,''));
  IF target_partner IS NOT NULL THEN
    INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
      VALUES(gen_random_uuid(),p_id,actor,target_partner,target_space,'viewer');
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','collection.create',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'collection.create',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.add_collection_moment(p_session text,p_command uuid,p_collection uuid,p_moment uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; target uuid;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_collection IS NULL OR p_moment IS NULL
    OR NOT app_internal.m08_can_edit(p_session,p_collection)
    OR NOT app_internal.m08_can_read_moment(p_session,p_moment) THEN
    RAISE EXCEPTION 'invalid collection membership' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_collection,p_moment)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'collection.moment.add' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'collection command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  INSERT INTO special_moments.collection_memberships(collection_id,moment_id,added_by)
    VALUES(p_collection,p_moment,actor) ON CONFLICT DO NOTHING;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','collection.moment.add',fingerprint,p_collection);
  PERFORM app_internal.m08_audit(actor,p_command,'collection.moment.add',p_collection);
  RETURN p_collection;
END $$;

CREATE FUNCTION app_internal.list_collections(p_session text)
RETURNS TABLE(id uuid,owner_id uuid,title text,description text,shared boolean,
  moment_count bigint,created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT c.id,c.owner_id,c.title,c.description,c.space_id IS NOT NULL,
    (SELECT count(*) FROM special_moments.collection_memberships cm
      JOIN account_platform.resources mr ON mr.id=cm.moment_id AND mr.deleted_at IS NULL
      WHERE cm.collection_id=c.id),
    c.created_at
  FROM special_moments.collections c
  JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL
  WHERE c.owner_id=app_internal.session_actor(p_session) OR app_internal.can_read_resource(p_session,c.id)
  ORDER BY c.created_at DESC,c.id DESC
$$;

CREATE FUNCTION app_internal.list_collection_moments(p_session text,p_collection uuid)
RETURNS TABLE(id uuid,title text,occurred_on date,state text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT m.id,m.title,m.occurred_on,m.state
  FROM special_moments.collection_memberships cm
  JOIN special_moments.moments m ON m.id=cm.moment_id
  JOIN account_platform.resources r ON r.id=m.id AND r.deleted_at IS NULL
  WHERE cm.collection_id=p_collection
    AND EXISTS(SELECT 1 FROM special_moments.collections c
      JOIN account_platform.resources cr ON cr.id=c.id AND cr.deleted_at IS NULL
      WHERE c.id=p_collection AND app_internal.can_read_resource(p_session,c.id))
    AND app_internal.m08_can_read_moment(p_session,m.id)
  ORDER BY m.occurred_on DESC,m.id
$$;

CREATE FUNCTION app_internal.remove_collection_moment(p_session text,p_command uuid,p_collection uuid,p_moment uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR NOT app_internal.m08_can_edit(p_session,p_collection) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_collection,p_moment)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'collection.moment.remove' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'collection command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  DELETE FROM special_moments.collection_memberships WHERE collection_id=p_collection AND moment_id=p_moment;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','collection.moment.remove',fingerprint,p_collection);
  PERFORM app_internal.m08_audit(actor,p_command,'collection.moment.remove',p_collection);
  RETURN p_collection;
END $$;

-- ---------------------------------------------------------------------------
-- Milestones: M05 anniversary is referenced, never copied as a second date.
-- ---------------------------------------------------------------------------
CREATE FUNCTION app_internal.create_milestone(p_session text,p_command uuid,p_id uuid,p_title text,
  p_description text,p_occurred_on date,p_anniversary uuid,p_shared boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  pair record; target_space uuid; target_partner uuid;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_title IS NULL
    OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR coalesce(length(p_description),0)>12000
    OR ((p_occurred_on IS NULL)=(p_anniversary IS NULL))
    OR (p_anniversary IS NOT NULL AND NOT EXISTS(
      SELECT 1 FROM couple_calendar.anniversaries a
      JOIN account_platform.resources r ON r.id=a.id AND r.module='M05' AND r.kind='anniversary'
        AND r.deleted_at IS NULL
      WHERE a.id=p_anniversary AND app_internal.can_read_resource(p_session,a.id))) THEN
    RAISE EXCEPTION 'invalid milestone' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),coalesce(p_description,''),
    p_occurred_on,p_anniversary,coalesce(p_shared,false))::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'milestone.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'milestone command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF coalesce(p_shared,false) OR p_anniversary IS NOT NULL THEN
    SELECT * INTO pair FROM app_internal.m08_partner(actor);
    IF NOT FOUND AND coalesce(p_shared,false) THEN RAISE EXCEPTION 'shared milestone denied' USING ERRCODE='42501'; END IF;
    IF FOUND THEN target_space:=pair.space_id; target_partner:=pair.partner_id; END IF;
  END IF;
  IF p_anniversary IS NOT NULL AND target_space IS NULL THEN
    RAISE EXCEPTION 'milestone space denied' USING ERRCODE='42501';
  END IF;
  IF p_shared AND target_partner IS NULL THEN RAISE EXCEPTION 'shared milestone denied' USING ERRCODE='42501'; END IF;
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(p_id,'M08','milestone',actor,'standard');
  INSERT INTO special_moments.milestones(id,owner_id,space_id,title,description,occurred_on,anniversary_id)
    VALUES(p_id,actor,target_space,btrim(p_title),coalesce(p_description,''),p_occurred_on,p_anniversary);
  IF target_partner IS NOT NULL THEN
    INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
      VALUES(gen_random_uuid(),p_id,actor,target_partner,target_space,'viewer');
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','milestone.create',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'milestone.create',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.list_milestones(p_session text)
RETURNS TABLE(id uuid,owner_id uuid,title text,description text,occurred_on date,
  anniversary_id uuid,anniversary_date date,state text,shared boolean,version bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT m.id,m.owner_id,m.title,m.description,m.occurred_on,m.anniversary_id,
    CASE WHEN m.anniversary_id IS NOT NULL AND app_internal.can_read_resource(p_session,m.anniversary_id)
      THEN (SELECT a.original_date FROM couple_calendar.anniversaries a WHERE a.id=m.anniversary_id) END,
    m.state,m.space_id IS NOT NULL,m.version
  FROM special_moments.milestones m
  JOIN account_platform.resources r ON r.id=m.id AND r.deleted_at IS NULL
  WHERE m.owner_id=app_internal.session_actor(p_session) OR app_internal.can_read_resource(p_session,m.id)
  ORDER BY coalesce(m.occurred_on,(SELECT a.original_date FROM couple_calendar.anniversaries a WHERE a.id=m.anniversary_id)) DESC,
    m.created_at DESC,m.id DESC
$$;

CREATE FUNCTION app_internal.update_milestone(p_session text,p_command uuid,p_id uuid,p_title text,
  p_description text,p_state text,p_expected_version bigint)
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
    p_state,p_expected_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'milestone.update' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'milestone command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.milestones WHERE id=p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF item.version<>p_expected_version THEN RAISE EXCEPTION 'milestone conflict' USING ERRCODE='40001'; END IF;
  UPDATE special_moments.milestones
    SET title=btrim(p_title),description=coalesce(p_description,''),state=p_state,
        archived_at=CASE WHEN p_state='archived' THEN coalesce(archived_at,clock_timestamp()) ELSE NULL END,
        updated_at=clock_timestamp(),version=version+1
    WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','milestone.update',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'milestone.update',p_id);
  RETURN p_id;
END $$;

REVOKE ALL ON FUNCTION app_internal.m08_partner(uuid),app_internal.m08_notify(uuid,uuid,text,uuid,text,text),
  app_internal.m08_audit(uuid,uuid,text,uuid),app_internal.m08_standard_resource_owner(text,uuid),
  app_internal.create_moment(text,uuid,uuid,text,text,date,time,text,text,boolean),
  app_internal.update_moment(text,uuid,uuid,text,text,date,time,text,text,bigint),
  app_internal.m08_can_read_moment(text,uuid),app_internal.list_moments(text,boolean),
  app_internal.add_moment_perspective(text,uuid,uuid,text),app_internal.list_moment_perspectives(text,uuid),
  app_internal.create_collection(text,uuid,uuid,text,text,boolean),
  app_internal.add_collection_moment(text,uuid,uuid,uuid),app_internal.list_collections(text),
  app_internal.list_collection_moments(text,uuid),app_internal.remove_collection_moment(text,uuid,uuid,uuid),
  app_internal.create_milestone(text,uuid,uuid,text,text,date,uuid,boolean),
  app_internal.list_milestones(text),app_internal.update_milestone(text,uuid,uuid,text,text,text,bigint)
  FROM PUBLIC;
