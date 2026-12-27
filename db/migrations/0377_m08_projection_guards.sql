-- M08. Membership and counts share the same permission-filtered projection.
CREATE OR REPLACE FUNCTION app_internal.list_collections(p_session text)
RETURNS TABLE(id uuid,owner_id uuid,title text,description text,shared boolean,
  moment_count bigint,created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT c.id,c.owner_id,c.title,c.description,c.space_id IS NOT NULL,
    (SELECT count(*) FROM app_internal.list_collection_moments(p_session,c.id)),
    c.created_at
  FROM special_moments.collections c
  JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL
  WHERE c.owner_id=app_internal.session_actor(p_session) OR app_internal.can_read_resource(p_session,c.id)
  ORDER BY c.created_at DESC,c.id DESC
$$;

-- Linking a calendar date never shares the milestone.
CREATE OR REPLACE FUNCTION app_internal.create_milestone(p_session text,p_command uuid,p_id uuid,p_title text,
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
  IF coalesce(p_shared,false) THEN
    SELECT * INTO pair FROM app_internal.m08_partner(actor);
    IF NOT FOUND AND coalesce(p_shared,false) THEN RAISE EXCEPTION 'shared milestone denied' USING ERRCODE='42501'; END IF;
    IF FOUND THEN target_space:=pair.space_id; target_partner:=pair.partner_id; END IF;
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

CREATE OR REPLACE FUNCTION app_internal.list_milestones(p_session text)
RETURNS TABLE(id uuid,owner_id uuid,title text,description text,occurred_on date,
  anniversary_id uuid,anniversary_date date,state text,shared boolean,version bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT m.id,m.owner_id,m.title,m.description,m.occurred_on,a.id,a.original_date,
    m.state,m.space_id IS NOT NULL,m.version
  FROM special_moments.milestones m
  LEFT JOIN couple_calendar.anniversaries a ON a.id=m.anniversary_id
    AND app_internal.can_read_resource(p_session,a.id)
  WHERE app_internal.can_read_resource(p_session,m.id)
  ORDER BY coalesce(m.occurred_on,a.original_date) DESC NULLS LAST,m.created_at DESC,m.id DESC
$$;

-- Serialize final write checks with permission changes and Trash.
CREATE FUNCTION app_internal.m08_lock_access(p_session text,p_id uuid,p_edit boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(p_session); creator uuid; pair uuid;
BEGIN
  SELECT owner_id INTO creator FROM account_platform.resources
    WHERE id=p_id AND module='M08' AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND OR actor IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF creator<>actor THEN
    SELECT g.space_id INTO pair FROM account_platform.resource_grants g
      WHERE g.resource_id=p_id AND g.grantee_id=actor AND g.revoked_at IS NULL
        AND (g.role='editor' OR (NOT p_edit AND g.role IN ('viewer','commenter')))
      ORDER BY g.id LIMIT 1 FOR SHARE;
    IF NOT FOUND OR NOT app_internal.m08_lock_pair(pair) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE='42501';
    END IF;
  END IF;
  IF NOT app_internal.can_read_resource(p_session,p_id)
      OR (p_edit AND NOT app_internal.m08_can_edit(p_session,p_id)) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_lock_access(text,uuid,boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.update_moment(p_session text,p_command uuid,p_id uuid,p_title text,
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
  PERFORM app_internal.m08_lock_access(p_session,p_id,true);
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

CREATE OR REPLACE FUNCTION app_internal.add_moment_perspective(p_session text,p_command uuid,p_moment uuid,p_body text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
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
  PERFORM app_internal.m08_lock_access(p_session,p_moment,false);
  INSERT INTO special_moments.moment_perspectives(moment_id,author_id,body,version)
    VALUES(p_moment,actor,p_body,1)
    ON CONFLICT (moment_id,author_id) DO UPDATE
      SET body=EXCLUDED.body,version=special_moments.moment_perspectives.version+1,updated_at=clock_timestamp();
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','moment.perspective',fingerprint,p_moment);
  PERFORM app_internal.m08_audit(actor,p_command,'moment.perspective',p_moment);
  RETURN p_moment;
END $$;

CREATE OR REPLACE FUNCTION app_internal.add_collection_moment(p_session text,p_command uuid,p_collection uuid,p_moment uuid)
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
  PERFORM app_internal.m08_lock_access(p_session,p_collection,true);
  PERFORM app_internal.m08_lock_access(p_session,p_moment,false);
  INSERT INTO special_moments.collection_memberships(collection_id,moment_id,added_by)
    VALUES(p_collection,p_moment,actor) ON CONFLICT DO NOTHING;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','collection.moment.add',fingerprint,p_collection);
  PERFORM app_internal.m08_audit(actor,p_command,'collection.moment.add',p_collection);
  RETURN p_collection;
END $$;

CREATE OR REPLACE FUNCTION app_internal.remove_collection_moment(p_session text,p_command uuid,p_collection uuid,p_moment uuid)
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
  PERFORM app_internal.m08_lock_access(p_session,p_collection,true);
  PERFORM app_internal.m08_lock_access(p_session,p_moment,false);
  DELETE FROM special_moments.collection_memberships WHERE collection_id=p_collection AND moment_id=p_moment;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','collection.moment.remove',fingerprint,p_collection);
  PERFORM app_internal.m08_audit(actor,p_command,'collection.moment.remove',p_collection);
  RETURN p_collection;
END $$;

CREATE OR REPLACE FUNCTION app_internal.update_milestone(p_session text,p_command uuid,p_id uuid,p_title text,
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
  PERFORM app_internal.m08_lock_access(p_session,p_id,true);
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

-- Generic grants cannot substitute for domain delivery/reveal.
CREATE FUNCTION app_internal.m08_validate_delivery_grant()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF EXISTS (SELECT FROM special_moments.love_letters l WHERE l.id=NEW.resource_id
      AND (l.state,l.recipient_id,l.space_id,l.author_id,NEW.role) IS DISTINCT FROM
        ('delivered'::text,NEW.grantee_id,NEW.space_id,NEW.granted_by,'viewer'::text))
    OR EXISTS (SELECT FROM special_moments.secret_surprises s WHERE s.id=NEW.resource_id
      AND (s.state,s.recipient_id,s.space_id,s.owner_id,NEW.role) IS DISTINCT FROM
        ('revealed'::text,NEW.grantee_id,NEW.space_id,NEW.granted_by,'viewer'::text)) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_validate_delivery_grant() FROM PUBLIC;
CREATE TRIGGER m08_validate_delivery_grant BEFORE INSERT OR UPDATE ON account_platform.resource_grants
  FOR EACH ROW WHEN (NEW.revoked_at IS NULL)
  EXECUTE FUNCTION app_internal.m08_validate_delivery_grant();
