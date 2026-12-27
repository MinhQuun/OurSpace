-- M08 Stage 11: Love Letters. Revisions are append-only, delivery snapshots
-- one immutable revision, and open/archive state belongs to each recipient.

CREATE FUNCTION app_internal.create_letter(p_session text,p_command uuid,p_id uuid,p_title text,p_body text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 200
    OR p_body IS NULL OR length(p_body)>30000 THEN
    RAISE EXCEPTION 'invalid letter' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),p_body)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'letter.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'letter command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(p_id,'M08','letter',actor,'standard');
  INSERT INTO special_moments.love_letters(id,author_id,title,state)
    VALUES(p_id,actor,btrim(p_title),'draft');
  INSERT INTO special_moments.letter_revisions(letter_id,revision,title,body,created_by)
    VALUES(p_id,1,btrim(p_title),p_body,actor);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','letter.create',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'letter.create',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.update_letter(p_session text,p_command uuid,p_id uuid,p_title text,p_body text,
  p_expected_version bigint)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  item special_moments.love_letters%ROWTYPE; next_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_expected_version IS NULL OR p_expected_version<1
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 200
    OR p_body IS NULL OR length(p_body)>30000 THEN
    RAISE EXCEPTION 'invalid letter update' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),p_body,p_expected_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'letter.update' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'letter command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.love_letters WHERE id=p_id AND author_id=actor FOR UPDATE;
  IF NOT FOUND OR item.state<>'draft' THEN RAISE EXCEPTION 'letter not editable' USING ERRCODE='42501'; END IF;
  IF item.version<>p_expected_version THEN RAISE EXCEPTION 'letter conflict' USING ERRCODE='40001'; END IF;
  SELECT coalesce(max(revision),0)+1 INTO next_revision FROM special_moments.letter_revisions WHERE letter_id=p_id;
  INSERT INTO special_moments.letter_revisions(letter_id,revision,title,body,created_by)
    VALUES(p_id,next_revision,btrim(p_title),p_body,actor);
  UPDATE special_moments.love_letters
    SET title=btrim(p_title),version=version+1,updated_at=clock_timestamp() WHERE id=p_id;
  UPDATE account_platform.resources SET version=version+1 WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','letter.update',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'letter.update',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.schedule_letter(p_session text,p_command uuid,p_id uuid,p_recipient uuid,
  p_scheduled_at timestamptz,p_timezone text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  item special_moments.love_letters%ROWTYPE; pair record;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_recipient IS NULL OR p_recipient=actor
    OR p_scheduled_at IS NULL OR NOT isfinite(p_scheduled_at) OR p_scheduled_at<=clock_timestamp()
    OR p_timezone IS NULL OR NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone) THEN
    RAISE EXCEPTION 'invalid letter schedule' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,p_recipient,
    extract(epoch FROM p_scheduled_at),p_timezone)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'letter.schedule' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'letter command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.love_letters WHERE id=p_id AND author_id=actor FOR UPDATE;
  IF NOT FOUND OR item.state<>'draft' THEN RAISE EXCEPTION 'letter not schedulable' USING ERRCODE='42501'; END IF;
  SELECT * INTO pair FROM app_internal.m08_partner(actor);
  IF NOT FOUND OR pair.partner_id<>p_recipient THEN
    RAISE EXCEPTION 'letter recipient denied' USING ERRCODE='42501';
  END IF;
  UPDATE special_moments.love_letters
    SET recipient_id=p_recipient,space_id=pair.space_id,scheduled_at=p_scheduled_at,timezone=p_timezone,
        state='scheduled',version=version+1,updated_at=clock_timestamp()
    WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','letter.schedule',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'letter.schedule',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.cancel_letter(p_session text,p_command uuid,p_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item special_moments.love_letters%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL THEN
    RAISE EXCEPTION 'invalid letter cancel' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'letter.cancel' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'letter command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.love_letters WHERE id=p_id AND author_id=actor FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF item.state IN ('delivered','processing') THEN
    RAISE EXCEPTION 'letter already delivered' USING ERRCODE='23514';
  END IF;
  IF item.state<>'cancelled' THEN
    UPDATE special_moments.love_letters
      SET state='cancelled',cancelled_at=clock_timestamp(),version=version+1,updated_at=clock_timestamp()
      WHERE id=p_id;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','letter.cancel',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'letter.cancel',p_id);
  RETURN p_id;
END $$;

-- Trusted scheduler entry for the signed-in author's due letters. Idempotent,
-- paused by D35 reveal policy, and never rewrites a delivered revision.
CREATE FUNCTION app_internal.process_due_letters(p_session text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; item record; delivered_count integer:=0; paused_count integer:=0;
  delivered_ids uuid[]:=ARRAY[]::uuid[]; action_id uuid; revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL THEN RETURN jsonb_build_object('delivered',delivered_ids,'paused',0); END IF;
  FOR item IN SELECT l.* FROM special_moments.love_letters l
    WHERE l.author_id=actor AND l.state='scheduled' AND l.scheduled_at<=statement_timestamp()
    ORDER BY l.scheduled_at,l.id FOR UPDATE SKIP LOCKED
  LOOP
    IF item.space_id IS NULL OR app_internal.m08_reveal_policy(item.space_id)<>'Allowed'
      OR NOT EXISTS(SELECT 1 FROM account_platform.couple_spaces s
        JOIN account_platform.couple_memberships am ON am.space_id=s.id AND am.account_id=item.author_id
        JOIN account_platform.couple_memberships rm ON rm.space_id=s.id AND rm.account_id=item.recipient_id
        JOIN account_platform.accounts aa ON aa.id=item.author_id AND aa.state='active'
        JOIN account_platform.accounts ra ON ra.id=item.recipient_id AND ra.state='active'
        WHERE s.id=item.space_id AND s.state='active') THEN
      paused_count:=paused_count+1;
      CONTINUE;
    END IF;
    SELECT coalesce(max(r.revision),1) INTO revision FROM special_moments.letter_revisions r WHERE r.letter_id=item.id;
    UPDATE special_moments.love_letters
      SET state='delivered',delivered_at=statement_timestamp(),delivered_revision=revision,
          version=version+1,updated_at=statement_timestamp()
      WHERE id=item.id AND state='scheduled';
    IF FOUND THEN
      INSERT INTO special_moments.letter_recipient_state(letter_id,recipient_id)
        VALUES(item.id,item.recipient_id) ON CONFLICT DO NOTHING;
      INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
        VALUES(gen_random_uuid(),item.id,item.author_id,item.recipient_id,item.space_id,'viewer')
        ON CONFLICT (resource_id,grantee_id,space_id) WHERE revoked_at IS NULL DO NOTHING;
      INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
        VALUES(item.id,'M08','letter',item.author_id,'standard') ON CONFLICT DO NOTHING;
      UPDATE account_platform.resources SET version=version+1 WHERE id=item.id;
      action_id:=gen_random_uuid();
      INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
        VALUES(item.author_id,action_id,'M08','letter.deliver',
          encode(sha256(convert_to(item.id::text||':'||revision::text,'UTF8')),'hex'),item.id);
      INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
        VALUES(gen_random_uuid(),item.author_id,action_id,'M08','letter.deliver',item.id);
      INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
        VALUES(gen_random_uuid(),item.author_id,action_id,'M08',item.id,revision,'letter.delivered');
      PERFORM app_internal.m08_notify(item.recipient_id,item.space_id,'m08_letter_delivered',item.id,
        'Một lá thư vừa được gửi đến bạn','/special-moments');
      delivered_count:=delivered_count+1;
      delivered_ids:=array_append(delivered_ids,item.id);
    END IF;
  END LOOP;
  RETURN jsonb_build_object('delivered',delivered_ids,'delivered_count',delivered_count,'paused',paused_count);
END $$;

CREATE FUNCTION app_internal.list_letters(p_session text)
RETURNS TABLE(id uuid,role text,title text,body text,state text,recipient_id uuid,author_id uuid,
  scheduled_at timestamptz,delivered_at timestamptz,opened_at timestamptz,revision bigint,version bigint,
  created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT l.id,'author'::text,l.title,
    (SELECT r.body FROM special_moments.letter_revisions r WHERE r.letter_id=l.id ORDER BY r.revision DESC LIMIT 1),
    l.state,l.recipient_id,l.author_id,l.scheduled_at,l.delivered_at,NULL::timestamptz,
    (SELECT max(r.revision) FROM special_moments.letter_revisions r WHERE r.letter_id=l.id),l.version,l.created_at
  FROM special_moments.love_letters l
  JOIN account_platform.resources res ON res.id=l.id AND res.deleted_at IS NULL
  WHERE l.author_id=app_internal.session_actor(p_session)
  UNION ALL
  SELECT l.id,'recipient'::text,l.title,
    (SELECT r.body FROM special_moments.letter_revisions r
      WHERE r.letter_id=l.id AND r.revision=l.delivered_revision),
    l.state,l.recipient_id,l.author_id,l.scheduled_at,l.delivered_at,rs.opened_at,
    l.delivered_revision,l.version,l.created_at
  FROM special_moments.love_letters l
  JOIN special_moments.letter_recipient_state rs ON rs.letter_id=l.id
    AND rs.recipient_id=app_internal.session_actor(p_session) AND rs.archived_at IS NULL
  JOIN account_platform.resources res ON res.id=l.id AND res.deleted_at IS NULL
  WHERE l.recipient_id=app_internal.session_actor(p_session) AND l.state='delivered'
    AND app_internal.can_read_resource(p_session,l.id)
  ORDER BY created_at DESC,id
$$;

CREATE FUNCTION app_internal.open_letter(p_session text,p_command uuid,p_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  item special_moments.love_letters%ROWTYPE; rev special_moments.letter_revisions%ROWTYPE;
  opened timestamptz; result jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL THEN
    RAISE EXCEPTION 'invalid letter open' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,'open')::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'letter.open' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'letter command conflict' USING ERRCODE='40001';
    END IF;
    SELECT jsonb_build_object('id',l.id,'title',r.title,'body',r.body,
      'delivered_at',l.delivered_at,'opened_at',rs.opened_at,'revision',l.delivered_revision) INTO result
      FROM special_moments.love_letters l
      JOIN special_moments.letter_revisions r ON r.letter_id=l.id AND r.revision=l.delivered_revision
      LEFT JOIN special_moments.letter_recipient_state rs ON rs.letter_id=l.id AND rs.recipient_id=actor
      WHERE l.id=p_id AND l.recipient_id=actor;
    IF result IS NULL THEN RAISE EXCEPTION 'letter denied' USING ERRCODE='42501'; END IF;
    RETURN result;
  END IF;
  SELECT * INTO item FROM special_moments.love_letters WHERE id=p_id AND recipient_id=actor
    AND state='delivered' FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_session,p_id) THEN
    RAISE EXCEPTION 'letter denied' USING ERRCODE='42501';
  END IF;
  SELECT * INTO rev FROM special_moments.letter_revisions WHERE letter_id=p_id AND revision=item.delivered_revision;
  IF NOT FOUND THEN RAISE EXCEPTION 'letter revision missing' USING ERRCODE='23514'; END IF;
  INSERT INTO special_moments.letter_recipient_state(letter_id,recipient_id)
    VALUES(p_id,actor) ON CONFLICT DO NOTHING;
  UPDATE special_moments.letter_recipient_state
    SET opened_at=coalesce(opened_at,statement_timestamp())
    WHERE letter_id=p_id AND recipient_id=actor RETURNING opened_at INTO opened;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','letter.open',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'letter.open',p_id);
  RETURN jsonb_build_object('id',item.id,'title',rev.title,'body',rev.body,
    'delivered_at',item.delivered_at,'opened_at',opened,'revision',item.delivered_revision);
END $$;

REVOKE ALL ON FUNCTION app_internal.create_letter(text,uuid,uuid,text,text),
  app_internal.update_letter(text,uuid,uuid,text,text,bigint),
  app_internal.schedule_letter(text,uuid,uuid,uuid,timestamptz,text),
  app_internal.cancel_letter(text,uuid,uuid),app_internal.process_due_letters(text),
  app_internal.list_letters(text),app_internal.open_letter(text,uuid,uuid) FROM PUBLIC;
