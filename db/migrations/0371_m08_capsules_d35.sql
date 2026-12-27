-- M08 Stage 11: Time Capsule builder, immutable seal manifest/snapshot,
-- per-recipient opening, collaboration confirmations, and D35 reconnect consent.

CREATE TABLE special_moments.time_capsule_collaborators (
  capsule_id uuid NOT NULL REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE,
  collaborator_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  added_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (capsule_id,collaborator_id)
);
ALTER TABLE special_moments.time_capsule_collaborators ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.time_capsule_collaborators FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.time_capsule_collaborators FROM PUBLIC;

CREATE FUNCTION app_internal.m08_reconnect_ready(p_space uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS(SELECT 1 FROM account_platform.couple_spaces s
    WHERE s.id=p_space AND s.state='frozen')
    AND (SELECT count(*) FROM account_platform.couple_memberships m
      JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
      WHERE m.space_id=p_space)=2
    AND (SELECT count(DISTINCT c.account_id) FROM special_moments.reconnect_consents c
      JOIN account_platform.couple_memberships m ON m.space_id=c.space_id AND m.account_id=c.account_id
      JOIN account_platform.accounts a ON a.id=c.account_id AND a.state='active'
      WHERE c.space_id=p_space
        AND c.consented_at >= coalesce((SELECT max(d.initiated_at) FROM account_platform.space_disconnects d
          WHERE d.space_id=p_space),'infinity'::timestamptz))=2
$$;

-- Direct frozen -> active remains forbidden; only both-consent reconnect can
-- pass this guard (and only while the space is still frozen).
CREATE OR REPLACE FUNCTION app_internal.guard_couple_identity()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF TG_TABLE_NAME='couple_memberships' THEN
    IF (NEW.space_id,NEW.account_id,NEW.slot,NEW.joined_at)
      IS DISTINCT FROM (OLD.space_id,OLD.account_id,OLD.slot,OLD.joined_at) THEN
      RAISE EXCEPTION 'immutable couple membership' USING ERRCODE='23514';
    END IF;
  ELSE
    IF (NEW.id,NEW.invitation_id,NEW.created_at) IS DISTINCT FROM (OLD.id,OLD.invitation_id,OLD.created_at)
      OR NOT ((OLD.state='active' AND NEW.state='disconnecting')
        OR (OLD.state='disconnecting' AND NEW.state='frozen')
        OR (OLD.state='frozen' AND NEW.state IN ('archived','closed'))
        OR (OLD.state='archived' AND NEW.state='closed')
        OR (OLD.state='frozen' AND NEW.state='active' AND app_internal.m08_reconnect_ready(OLD.id))) THEN
      RAISE EXCEPTION 'invalid couple space transition' USING ERRCODE='23514';
    END IF;
    NEW.version:=OLD.version+1;
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION app_internal.m08_consent_reconnect(p_session text,p_command uuid,p_space uuid,p_confirmed boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  space_state text; consents integer; result jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_space IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid reconnect consent' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_space,true)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'space.reconnect.consent' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'reconnect command conflict' USING ERRCODE='40001';
    END IF;
    SELECT s.state INTO space_state FROM account_platform.couple_spaces s WHERE s.id=p_space;
    RETURN jsonb_build_object('space_id',p_space,'state',space_state,'policy',app_internal.m08_reveal_policy(p_space),
      'consented',true);
  END IF;
  IF NOT EXISTS(SELECT 1 FROM account_platform.couple_memberships m
    JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
    WHERE m.space_id=p_space AND m.account_id=actor) THEN
    RAISE EXCEPTION 'reconnect denied' USING ERRCODE='42501';
  END IF;
  SELECT state INTO space_state FROM account_platform.couple_spaces WHERE id=p_space FOR UPDATE;
  IF space_state IS NULL THEN RAISE EXCEPTION 'reconnect denied' USING ERRCODE='42501'; END IF;
  IF space_state IN ('archived','closed') THEN
    RAISE EXCEPTION 'space closed' USING ERRCODE='23514';
  END IF;
  IF space_state='active' THEN
    RETURN jsonb_build_object('space_id',p_space,'state','active','policy','Allowed','consented',true);
  END IF;
  INSERT INTO special_moments.reconnect_consents(space_id,account_id,command_id)
    VALUES(p_space,actor,p_command) ON CONFLICT DO NOTHING;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','space.reconnect.consent',fingerprint,p_space);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M08','space.reconnect.consent',p_space);
  IF space_state='frozen' AND app_internal.m08_reconnect_ready(p_space) THEN
    UPDATE account_platform.couple_spaces SET state='active' WHERE id=p_space AND state='frozen';
    space_state:='active';
  END IF;
  SELECT count(DISTINCT c.account_id) INTO consents FROM special_moments.reconnect_consents c
    WHERE c.space_id=p_space AND c.consented_at >= coalesce((SELECT max(d.initiated_at)
      FROM account_platform.space_disconnects d WHERE d.space_id=p_space),'infinity'::timestamptz);
  RETURN jsonb_build_object('space_id',p_space,'state',space_state,
    'policy',app_internal.m08_reveal_policy(p_space),'consented',true,'consents',consents);
END $$;

CREATE FUNCTION app_internal.m08_capsule_writable(p_session text,p_capsule uuid)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS(
    SELECT 1 FROM special_moments.time_capsules c
    JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL AND r.access_mode='conditional'
    JOIN account_platform.couple_spaces s ON s.id=c.space_id AND s.state='active'
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session) AS actor) a
    WHERE c.id=p_capsule AND c.state IN ('draft','ready') AND a.actor IS NOT NULL
      AND (c.owner_id=a.actor OR EXISTS(SELECT 1 FROM special_moments.time_capsule_collaborators tc
        WHERE tc.capsule_id=c.id AND tc.collaborator_id=a.actor))
      AND app_internal.lock_active_space_write(p_session,c.space_id) IS NOT DISTINCT FROM a.actor)
$$;

CREATE FUNCTION app_internal.create_capsule_draft(p_session text,p_command uuid,p_id uuid,p_title text,
  p_unlock_at timestamptz,p_timezone text,p_reveal_mode text,p_anniversary uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  pair record; target_space uuid; target_partner uuid;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_title IS NULL
    OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR p_unlock_at IS NULL OR NOT isfinite(p_unlock_at)
    OR p_timezone IS NULL OR NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone)
    OR p_reveal_mode NOT IN ('secret','countdown')
    OR (p_anniversary IS NOT NULL AND NOT EXISTS(
      SELECT 1 FROM couple_calendar.anniversaries a
      JOIN account_platform.resources r ON r.id=a.id AND r.module='M05' AND r.kind='anniversary'
        AND r.deleted_at IS NULL
      WHERE a.id=p_anniversary AND app_internal.can_read_resource(p_session,a.id))) THEN
    RAISE EXCEPTION 'invalid capsule draft' USING ERRCODE='22023';
  END IF;
  IF p_unlock_at<=clock_timestamp() THEN RAISE EXCEPTION 'invalid time' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),
    extract(epoch FROM p_unlock_at),p_timezone,p_reveal_mode,p_anniversary)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.draft.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO pair FROM app_internal.m08_partner(actor);
  IF NOT FOUND THEN RAISE EXCEPTION 'capsule space denied' USING ERRCODE='42501'; END IF;
  target_space:=pair.space_id;
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(p_id,'M08','time_capsule',actor,'conditional');
  INSERT INTO special_moments.time_capsules(id,owner_id,recipient_id,space_id,anniversary_id,title,
    content,unlock_at,timezone,reveal_mode,state,sealed_at)
    VALUES(p_id,actor,NULL,target_space,p_anniversary,btrim(p_title),NULL,p_unlock_at,p_timezone,
      p_reveal_mode,'draft',clock_timestamp());
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.draft.create',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.draft.create',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.update_capsule_draft(p_session text,p_command uuid,p_id uuid,p_title text,
  p_unlock_at timestamptz,p_timezone text,p_reveal_mode text,p_expected_version bigint)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item special_moments.time_capsules%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_expected_version IS NULL OR p_expected_version<1
    OR NOT app_internal.m08_capsule_writable(p_session,p_id)
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 160
    OR p_unlock_at IS NULL OR NOT isfinite(p_unlock_at) OR p_unlock_at<=clock_timestamp()
    OR p_timezone IS NULL OR NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone)
    OR p_reveal_mode NOT IN ('secret','countdown') THEN
    RAISE EXCEPTION 'invalid capsule update' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),
    extract(epoch FROM p_unlock_at),p_timezone,p_reveal_mode,p_expected_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.draft.update' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.time_capsules WHERE id=p_id FOR UPDATE;
  IF NOT FOUND OR item.version<>p_expected_version THEN
    RAISE EXCEPTION 'capsule conflict' USING ERRCODE='40001';
  END IF;
  UPDATE special_moments.time_capsules SET title=btrim(p_title),unlock_at=p_unlock_at,
    timezone=p_timezone,reveal_mode=p_reveal_mode,updated_at=clock_timestamp() WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.draft.update',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.draft.update',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.set_capsule_item(p_session text,p_command uuid,p_capsule uuid,p_position integer,
  p_kind text,p_text text,p_media uuid,p_link text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item_id uuid;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_position IS NULL
    OR p_position<0 OR p_position>99 OR p_kind NOT IN ('text','photo','video','link')
    OR (p_kind='text' AND (p_text IS NULL OR length(btrim(p_text))=0 OR length(p_text)>20000
      OR p_media IS NOT NULL OR p_link IS NOT NULL))
    OR (p_kind IN ('photo','video') AND (p_media IS NULL OR p_text IS NOT NULL OR p_link IS NOT NULL
      OR NOT app_internal.can_read_resource(p_session,p_media)))
    OR (p_kind='link' AND (p_link IS NULL OR p_link !~ '^https?://[^[:space:]]{1,500}$'
      OR p_text IS NOT NULL OR p_media IS NOT NULL))
    OR NOT app_internal.m08_capsule_writable(p_session,p_capsule) THEN
    RAISE EXCEPTION 'invalid capsule item' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_capsule,p_position,p_kind,
    p_text,p_media,p_link)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.item.set' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  INSERT INTO special_moments.time_capsule_items(id,capsule_id,position,kind,text_content,media_resource_id,link_url)
    VALUES(gen_random_uuid(),p_capsule,p_position,p_kind,p_text,p_media,p_link)
    ON CONFLICT (capsule_id,position) DO UPDATE
      SET kind=EXCLUDED.kind,text_content=EXCLUDED.text_content,
          media_resource_id=EXCLUDED.media_resource_id,link_url=EXCLUDED.link_url
    RETURNING id INTO item_id;
  UPDATE special_moments.time_capsules SET updated_at=clock_timestamp() WHERE id=p_capsule;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.item.set',fingerprint,p_capsule);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.item.set',p_capsule);
  RETURN p_capsule;
END $$;

CREATE FUNCTION app_internal.remove_capsule_item(p_session text,p_command uuid,p_capsule uuid,p_position integer)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_position IS NULL
    OR NOT app_internal.m08_capsule_writable(p_session,p_capsule) THEN
    RAISE EXCEPTION 'capsule item denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_capsule,p_position)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.item.remove' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  DELETE FROM special_moments.time_capsule_items WHERE capsule_id=p_capsule AND position=p_position;
  UPDATE special_moments.time_capsules SET updated_at=clock_timestamp() WHERE id=p_capsule;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.item.remove',fingerprint,p_capsule);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.item.remove',p_capsule);
  RETURN p_capsule;
END $$;

CREATE FUNCTION app_internal.set_capsule_recipients(p_session text,p_command uuid,p_capsule uuid,p_recipients uuid[])
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  item special_moments.time_capsules%ROWTYPE; rid uuid; legacy_recipient uuid; recipient_count integer;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL
    OR p_recipients IS NULL OR cardinality(p_recipients)>2
    OR NOT app_internal.m08_capsule_writable(p_session,p_capsule) THEN
    RAISE EXCEPTION 'invalid capsule recipients' USING ERRCODE='22023';
  END IF;
  SELECT * INTO item FROM special_moments.time_capsules WHERE id=p_capsule FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'capsule denied' USING ERRCODE='42501'; END IF;
  IF cardinality(p_recipients) <> (SELECT count(DISTINCT x) FROM unnest(p_recipients) x) THEN
    RAISE EXCEPTION 'duplicate capsule recipient' USING ERRCODE='22023';
  END IF;
  FOREACH rid IN ARRAY p_recipients LOOP
    IF NOT EXISTS(SELECT 1 FROM account_platform.couple_memberships m
      JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
      WHERE m.space_id=item.space_id AND m.account_id=rid) THEN
      RAISE EXCEPTION 'capsule recipient denied' USING ERRCODE='42501';
    END IF;
  END LOOP;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_capsule,p_recipients)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.recipients.set' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  DELETE FROM special_moments.time_capsule_recipients WHERE capsule_id=p_capsule;
  FOREACH rid IN ARRAY p_recipients LOOP
    INSERT INTO special_moments.time_capsule_recipients(capsule_id,recipient_id)
      VALUES(p_capsule,rid) ON CONFLICT DO NOTHING;
  END LOOP;
  SELECT u.x INTO legacy_recipient FROM unnest(p_recipients) AS u(x) WHERE u.x<>item.owner_id LIMIT 1;
  UPDATE special_moments.time_capsules SET recipient_id=legacy_recipient,updated_at=clock_timestamp()
    WHERE id=p_capsule;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.recipients.set',fingerprint,p_capsule);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.recipients.set',p_capsule);
  RETURN p_capsule;
END $$;

CREATE FUNCTION app_internal.add_capsule_collaborator(p_session text,p_command uuid,p_capsule uuid,p_collaborator uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item special_moments.time_capsules%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_collaborator IS NULL
    OR NOT app_internal.m08_capsule_writable(p_session,p_capsule) THEN
    RAISE EXCEPTION 'capsule collaborator denied' USING ERRCODE='42501';
  END IF;
  SELECT * INTO item FROM special_moments.time_capsules WHERE id=p_capsule FOR UPDATE;
  IF NOT FOUND OR item.owner_id<>actor OR p_collaborator=actor THEN
    RAISE EXCEPTION 'capsule collaborator denied' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM account_platform.couple_memberships m
    JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
    WHERE m.space_id=item.space_id AND m.account_id=p_collaborator) THEN
    RAISE EXCEPTION 'capsule collaborator denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_capsule,p_collaborator)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.collaborator.add' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  INSERT INTO special_moments.time_capsule_collaborators(capsule_id,collaborator_id)
    VALUES(p_capsule,p_collaborator) ON CONFLICT DO NOTHING;
  UPDATE special_moments.time_capsules SET updated_at=clock_timestamp() WHERE id=p_capsule;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.collaborator.add',fingerprint,p_capsule);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.collaborator.add',p_capsule);
  RETURN p_capsule;
END $$;

CREATE FUNCTION app_internal.confirm_capsule(p_session text,p_command uuid,p_capsule uuid,p_revision bigint)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item special_moments.time_capsules%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_revision IS NULL OR p_revision<1
    OR NOT app_internal.m08_capsule_writable(p_session,p_capsule) THEN
    RAISE EXCEPTION 'capsule confirmation denied' USING ERRCODE='42501';
  END IF;
  SELECT * INTO item FROM special_moments.time_capsules WHERE id=p_capsule FOR UPDATE;
  IF NOT FOUND OR item.version<>p_revision THEN
    RAISE EXCEPTION 'capsule confirmation conflict' USING ERRCODE='40001';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_capsule,p_revision)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.confirm' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN true;
  END IF;
  INSERT INTO special_moments.time_capsule_confirmations(capsule_id,collaborator_id,revision)
    VALUES(p_capsule,actor,p_revision) ON CONFLICT DO NOTHING;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.confirm',fingerprint,p_capsule);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.confirm',p_capsule);
  RETURN true;
END $$;

CREATE FUNCTION app_internal.seal_time_capsule(p_session text,p_command uuid,p_capsule uuid,p_confirmed boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  item special_moments.time_capsules%ROWTYPE; manifest jsonb; snap jsonb; new_version bigint;
  recipients jsonb; legacy_recipient uuid; recipient_count integer; item_count integer;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_confirmed IS DISTINCT FROM true
    OR NOT app_internal.m08_capsule_writable(p_session,p_capsule) THEN
    RAISE EXCEPTION 'capsule seal denied' USING ERRCODE='42501';
  END IF;
  SELECT * INTO item FROM special_moments.time_capsules WHERE id=p_capsule FOR UPDATE;
  IF NOT FOUND OR item.owner_id<>actor OR item.state NOT IN ('draft','ready') THEN
    RAISE EXCEPTION 'capsule seal denied' USING ERRCODE='42501';
  END IF;
  IF item.unlock_at<=clock_timestamp() THEN
    RAISE EXCEPTION 'invalid time' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_capsule,item.version,true)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.seal.full' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT count(*) INTO recipient_count FROM special_moments.time_capsule_recipients WHERE capsule_id=p_capsule;
  IF recipient_count<1 THEN RAISE EXCEPTION 'capsule needs recipient' USING ERRCODE='22023'; END IF;
  SELECT count(*) INTO item_count FROM special_moments.time_capsule_items WHERE capsule_id=p_capsule;
  IF item_count<1 THEN RAISE EXCEPTION 'capsule needs item' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS(SELECT 1 FROM special_moments.time_capsule_confirmations
    WHERE capsule_id=p_capsule AND collaborator_id=actor AND revision=item.version) THEN
    RAISE EXCEPTION 'capsule confirmation required' USING ERRCODE='42501';
  END IF;
  IF EXISTS(SELECT 1 FROM special_moments.time_capsule_collaborators tc
    WHERE tc.capsule_id=p_capsule AND NOT EXISTS(
      SELECT 1 FROM special_moments.time_capsule_confirmations cf
      WHERE cf.capsule_id=p_capsule AND cf.collaborator_id=tc.collaborator_id AND cf.revision=item.version)) THEN
    RAISE EXCEPTION 'capsule collaborator confirmation required' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_agg(jsonb_build_object('position',i.position,'kind',i.kind,'text',i.text_content,
      'media_resource_id',i.media_resource_id,'link_url',i.link_url) ORDER BY i.position)
    INTO manifest FROM special_moments.time_capsule_items i WHERE i.capsule_id=p_capsule;
  SELECT jsonb_agg(jsonb_build_object('recipient_id',r.recipient_id) ORDER BY r.recipient_id)
    INTO recipients FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=p_capsule;
  SELECT r.recipient_id INTO legacy_recipient FROM special_moments.time_capsule_recipients r
    WHERE r.capsule_id=p_capsule AND r.recipient_id<>item.owner_id ORDER BY r.recipient_id LIMIT 1;
  snap:=jsonb_build_object('schema','m08.capsule.v1','id',p_capsule,'title',item.title,
    'unlock_at',item.unlock_at,'timezone',item.timezone,'reveal_mode',item.reveal_mode,
    'items',coalesce(manifest,'[]'::jsonb),'recipients',coalesce(recipients,'[]'::jsonb));
  UPDATE special_moments.time_capsules
    SET state='sealed',sealed_at=clock_timestamp(),recipient_id=legacy_recipient,
        updated_at=clock_timestamp()
    WHERE id=p_capsule RETURNING version INTO new_version;
  INSERT INTO special_moments.time_capsule_snapshots(capsule_id,sealed_version,original_unlock_at,manifest,snapshot)
    VALUES(p_capsule,new_version,item.unlock_at,coalesce(manifest,'[]'::jsonb),snap);
  UPDATE account_platform.resources SET version=version+1 WHERE id=p_capsule;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.seal.full',fingerprint,p_capsule);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M08','capsule.seal.full',p_capsule);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M08',p_capsule,new_version,'capsule.sealed');
  RETURN p_capsule;
END $$;

CREATE FUNCTION app_internal.list_my_capsules(p_session text)
RETURNS TABLE(id uuid,title text,state text,reveal_mode text,unlock_at timestamptz,timezone text,
  sealed_at timestamptz,version bigint,anniversary_id uuid,recipient_count bigint,item_count bigint,
  created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT c.id,c.title,c.state,c.reveal_mode,c.unlock_at,c.timezone,c.sealed_at,c.version,
    c.anniversary_id,
    (SELECT count(*) FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=c.id),
    (SELECT count(*) FROM special_moments.time_capsule_items i WHERE i.capsule_id=c.id),
    c.created_at
  FROM special_moments.time_capsules c
  JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL
  WHERE c.owner_id=app_internal.session_actor(p_session)
  ORDER BY c.created_at DESC,c.id DESC
$$;

CREATE FUNCTION app_internal.read_my_capsule(p_session text,p_capsule uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'id',c.id,'owner_id',c.owner_id,'title',c.title,'state',c.state,'reveal_mode',c.reveal_mode,
    'unlock_at',c.unlock_at,'timezone',c.timezone,'version',c.version,'anniversary_id',c.anniversary_id,
    'sealed_at',c.sealed_at,'cancelled_at',c.cancelled_at,'revoked_at',c.revoked_at,
    'items',CASE WHEN c.state IN ('draft','ready') THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('position',i.position,'kind',i.kind,'text',i.text_content,
        'media_resource_id',i.media_resource_id,'link_url',i.link_url) ORDER BY i.position)
      FROM special_moments.time_capsule_items i WHERE i.capsule_id=c.id),'[]'::jsonb) ELSE '[]'::jsonb END,
    'recipients',coalesce((SELECT jsonb_agg(r.recipient_id ORDER BY r.recipient_id)
      FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=c.id),'[]'::jsonb),
    'collaborators',coalesce((SELECT jsonb_agg(tc.collaborator_id ORDER BY tc.collaborator_id)
      FROM special_moments.time_capsule_collaborators tc WHERE tc.capsule_id=c.id),'[]'::jsonb),
    'confirmed_revisions',coalesce((SELECT jsonb_agg(DISTINCT cf.revision)
      FROM special_moments.time_capsule_confirmations cf
      WHERE cf.capsule_id=c.id AND cf.revision=c.version),'[]'::jsonb))
  FROM special_moments.time_capsules c
  JOIN account_platform.resources res ON res.id=c.id AND res.deleted_at IS NULL
  JOIN account_platform.couple_spaces s ON s.id=c.space_id AND s.state='active'
  WHERE c.id=p_capsule AND (c.owner_id=app_internal.session_actor(p_session)
    OR EXISTS(SELECT 1 FROM special_moments.time_capsule_collaborators tc
      WHERE tc.capsule_id=c.id AND tc.collaborator_id=app_internal.session_actor(p_session)))
$$;

-- ---------------------------------------------------------------------------
-- Legacy-compatible conditional read/action functions remain the only way a
-- recipient can reach a Capsule. D35 pauses eligibility; opened is per-recipient.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app_internal.available_time_capsules(p_session_hash text,p_id uuid DEFAULT NULL)
RETURNS TABLE(id uuid,anniversary_id uuid,opened boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT c.id,
    CASE WHEN app_internal.can_read_resource(p_session_hash,c.anniversary_id) THEN c.anniversary_id END,
    (coalesce((SELECT r.opened_at FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id=c.id AND r.recipient_id=app_internal.session_actor(p_session_hash)),c.opened_at) IS NOT NULL)
  FROM special_moments.time_capsules c
  JOIN account_platform.resources res ON res.id=c.id AND res.deleted_at IS NULL AND res.access_mode='conditional'
  JOIN account_platform.couple_spaces s ON s.id=c.space_id AND s.state='active'
  JOIN account_platform.accounts a ON a.id=c.owner_id AND a.state='active'
  WHERE (p_id IS NULL OR c.id=p_id) AND c.cancelled_at IS NULL AND c.revoked_at IS NULL
    AND c.unlock_at<=statement_timestamp()
    AND app_internal.m08_reveal_policy(c.space_id)='Allowed'
    AND (exists(SELECT 1 FROM special_moments.time_capsule_recipients r
          WHERE r.capsule_id=c.id AND r.recipient_id=app_internal.session_actor(p_session_hash))
      OR (NOT exists(SELECT 1 FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=c.id)
          AND c.recipient_id=app_internal.session_actor(p_session_hash)))
  ORDER BY c.unlock_at,c.id
$$;

CREATE OR REPLACE FUNCTION app_internal.act_on_time_capsule(p_session_hash text,p_id uuid,p_action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; item special_moments.time_capsules%ROWTYPE; action_id uuid:=gen_random_uuid();
  result jsonb; acted_at timestamptz; recipient_row boolean; snap jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN NULL; END IF;
  IF p_action='open' THEN
    SELECT c.* INTO item FROM special_moments.time_capsules c
      WHERE c.id=p_id AND (EXISTS(SELECT 1 FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id=c.id AND r.recipient_id=actor) OR c.recipient_id=actor)
      FOR UPDATE;
  ELSE
    SELECT c.* INTO item FROM special_moments.time_capsules c
      WHERE c.id=p_id AND c.owner_id=actor FOR UPDATE;
  END IF;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF p_action='open' THEN
    IF app_internal.lock_active_space_write(p_session_hash,item.space_id) IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  ELSE
    PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id=actor AND token_hash=p_session_hash
      AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
  END IF;
  IF app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  acted_at:=clock_timestamp();
  CASE p_action
    WHEN 'open' THEN
      PERFORM 1 FROM account_platform.resources WHERE id=p_id AND deleted_at IS NULL FOR SHARE;
      IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM app_internal.available_time_capsules(p_session_hash,p_id))
        THEN RETURN NULL; END IF;
      SELECT snapshot INTO snap FROM special_moments.time_capsule_snapshots WHERE capsule_id=p_id;
      result:=jsonb_build_object('opened',true,'title',item.title,'content',item.content);
      IF snap IS NOT NULL THEN
        result:=result||jsonb_build_object('items',coalesce(snap->'items','[]'::jsonb));
      END IF;
      SELECT EXISTS(SELECT 1 FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id=item.id AND r.recipient_id=actor) INTO recipient_row;
      IF recipient_row THEN
        IF EXISTS(SELECT 1 FROM special_moments.time_capsule_recipients r
          WHERE r.capsule_id=item.id AND r.recipient_id=actor AND r.opened_at IS NOT NULL) THEN RETURN result; END IF;
        UPDATE special_moments.time_capsule_recipients SET opened_at=acted_at
          WHERE capsule_id=item.id AND recipient_id=actor;
      ELSE
        IF item.opened_at IS NOT NULL THEN RETURN result; END IF;
        UPDATE special_moments.time_capsules SET opened_at=acted_at WHERE id=p_id;
      END IF;
    WHEN 'cancel' THEN
      result:='{"cancelled":true}';
      IF item.cancelled_at IS NOT NULL THEN RETURN result; END IF;
      IF item.revoked_at IS NOT NULL OR acted_at>=item.unlock_at THEN RETURN NULL; END IF;
      UPDATE special_moments.time_capsules SET cancelled_at=acted_at WHERE id=p_id;
    WHEN 'revoke' THEN
      result:='{"revoked":true}';
      IF item.revoked_at IS NOT NULL THEN RETURN result; END IF;
      IF item.cancelled_at IS NOT NULL THEN RETURN NULL; END IF;
      UPDATE special_moments.time_capsules SET revoked_at=acted_at WHERE id=p_id;
    ELSE RETURN NULL;
  END CASE;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,action_id,'M08','capsule.'||p_action,
      encode(sha256(convert_to(p_id::text||':'||p_action,'UTF8')),'hex'),p_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,action_id,'M08','capsule.'||p_action,p_id);
  RETURN result;
END $$;

REVOKE ALL ON FUNCTION app_internal.m08_reconnect_ready(uuid),app_internal.guard_couple_identity(),
  app_internal.m08_consent_reconnect(text,uuid,uuid,boolean),app_internal.m08_capsule_writable(text,uuid),
  app_internal.create_capsule_draft(text,uuid,uuid,text,timestamptz,text,text,uuid),
  app_internal.update_capsule_draft(text,uuid,uuid,text,timestamptz,text,text,bigint),
  app_internal.set_capsule_item(text,uuid,uuid,integer,text,text,uuid,text),
  app_internal.remove_capsule_item(text,uuid,uuid,integer),
  app_internal.set_capsule_recipients(text,uuid,uuid,uuid[]),
  app_internal.add_capsule_collaborator(text,uuid,uuid,uuid),
  app_internal.confirm_capsule(text,uuid,uuid,bigint),
  app_internal.seal_time_capsule(text,uuid,uuid,boolean),
  app_internal.list_my_capsules(text),app_internal.read_my_capsule(text,uuid),
  app_internal.available_time_capsules(text,uuid),app_internal.act_on_time_capsule(text,uuid,text) FROM PUBLIC;
