-- M08 D07–09, D24. The worker consumes only identifiers from the outbox.
-- It never needs a sender's cookie. An old version cannot deliver again.
CREATE FUNCTION app_internal.m08_enqueue_letter()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,
    source_revision,event_type,available_at)
  SELECT gen_random_uuid(),NEW.actor_id,NEW.command_id,'M08',l.id,l.version,'letter.due',l.scheduled_at
  FROM special_moments.love_letters l
  WHERE l.id=NEW.result_ref AND l.author_id=NEW.actor_id AND l.state='scheduled'
  ON CONFLICT (source_module,source_id,source_revision,event_type) DO NOTHING;
  RETURN NEW;
END $$;
CREATE TRIGGER m08_enqueue_letter AFTER INSERT ON app_internal.command_receipts
  FOR EACH ROW WHEN (NEW.module='M08' AND NEW.action IN ('letter.schedule','letter.send','letter.retry','item.resume'))
  EXECUTE FUNCTION app_internal.m08_enqueue_letter();

-- Backfill schedules on upgrades. Never replay a cancellation or delivery.
INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,
    source_revision,event_type,available_at)
SELECT gen_random_uuid(),l.author_id,q.command_id,'M08',l.id,l.version,'letter.due',l.scheduled_at
FROM special_moments.love_letters l CROSS JOIN LATERAL (
  SELECT command_id FROM app_internal.command_receipts
  WHERE actor_id=l.author_id AND result_ref=l.id AND module='M08'
    AND action IN ('letter.schedule','item.resume') ORDER BY committed_at DESC LIMIT 1
) q WHERE l.state='scheduled'
ON CONFLICT (source_module,source_id,source_revision,event_type) DO NOTHING;

CREATE FUNCTION app_internal.m08_letter_body_guard()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF NEW.state='scheduled' AND coalesce((SELECT body FROM special_moments.letter_revisions
      WHERE letter_id=NEW.id ORDER BY revision DESC LIMIT 1),'') !~ '[^[:space:]]' THEN
    RAISE EXCEPTION 'missing letter body' USING ERRCODE='22023';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER require_letter_body BEFORE UPDATE OF state ON special_moments.love_letters
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_letter_body_guard();

CREATE FUNCTION app_internal.m08_lock_pair(p_space uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  PERFORM FROM account_platform.accounts WHERE id IN
    (SELECT account_id FROM account_platform.couple_memberships WHERE space_id=p_space)
    ORDER BY id FOR SHARE;
  PERFORM FROM account_platform.couple_spaces WHERE id=p_space AND state='active' FOR SHARE;
  RETURN FOUND AND app_internal.m08_reveal_policy(p_space)='Allowed';
END $$;

CREATE FUNCTION app_internal.m08_deliver_letter(p_id uuid,p_version bigint,p_event uuid)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE item special_moments.love_letters%ROWTYPE; revision bigint; action_id uuid:=p_event;
BEGIN
  SELECT * INTO item FROM special_moments.love_letters WHERE id=p_id FOR UPDATE;
  IF NOT FOUND OR item.state<>'scheduled' OR item.version<>p_version
     OR item.cancelled_at IS NOT NULL THEN RETURN 'obsolete'; END IF;
  IF item.scheduled_at>app_internal.m08_now() THEN RETURN 'later'; END IF;
  IF NOT app_internal.m08_lock_pair(item.space_id)
    OR app_internal.m08_member_space(item.author_id,item.recipient_id) IS DISTINCT FROM item.space_id
    THEN RETURN 'paused'; END IF;
  PERFORM FROM account_platform.resources WHERE id=p_id AND owner_id=item.author_id
    AND deleted_at IS NULL AND module='M08' AND kind='letter' FOR UPDATE;
  IF NOT FOUND OR EXISTS (SELECT FROM account_platform.resource_grants
      WHERE resource_id=p_id AND revoked_at IS NOT NULL) THEN RETURN 'obsolete'; END IF;
  SELECT r.revision INTO revision FROM special_moments.letter_revisions r
    WHERE r.letter_id=p_id ORDER BY r.revision DESC LIMIT 1;
  UPDATE special_moments.love_letters SET state='processing' WHERE id=p_id;
  UPDATE special_moments.love_letters SET state='delivered',delivered_at=app_internal.m08_now(),
    delivered_revision=revision,version=version+1,updated_at=app_internal.m08_now() WHERE id=p_id;
  INSERT INTO special_moments.letter_recipient_state(letter_id,recipient_id)
    VALUES(item.id,item.recipient_id) ON CONFLICT DO NOTHING;
  INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
    VALUES(gen_random_uuid(),item.id,item.author_id,item.recipient_id,item.space_id,'viewer')
    ON CONFLICT (resource_id,grantee_id,space_id) WHERE revoked_at IS NULL DO NOTHING;
  UPDATE account_platform.resources SET version=version+1 WHERE id=item.id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(item.author_id,action_id,'M08','letter.deliver',
      encode(sha256(convert_to(item.id::text||':'||revision::text,'UTF8')),'hex'),item.id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),item.author_id,action_id,'M08','letter.deliver',item.id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),item.author_id,action_id,'M08',item.id,revision,'letter.delivered');
  RETURN 'delivered';
END $$;

CREATE FUNCTION app_internal.m08_run_letters(p_author uuid DEFAULT NULL,p_only uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE job record; outcome text; ids uuid[]:='{}'; paused integer:=0; failed integer:=0;
BEGIN
  FOR job IN SELECT o.* FROM app_internal.outbox o
    JOIN special_moments.love_letters l ON l.id=o.source_id
    WHERE o.source_module='M08' AND o.event_type='letter.due' AND o.completed_at IS NULL
      AND (p_author IS NULL OR l.author_id=p_author) AND (p_only IS NULL OR l.id=p_only)
      AND (l.scheduled_at<=app_internal.m08_now() OR l.state<>'scheduled' OR l.version<>o.source_revision)
    ORDER BY o.available_at,o.event_id LIMIT 50 FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      outcome:=app_internal.m08_deliver_letter(job.source_id,job.source_revision,job.event_id);
    EXCEPTION WHEN OTHERS THEN
      -- Roll back the whole business operation. Do not persist error text.
      UPDATE special_moments.love_letters SET state='failed',updated_at=clock_timestamp()
        WHERE id=job.source_id AND state='scheduled' AND version=job.source_revision;
      outcome:='failed';
      failed:=failed+1;
    END;
    IF outcome='delivered' THEN ids:=array_append(ids,job.source_id);
    ELSIF outcome='paused' THEN paused:=paused+1;
    END IF;
    IF outcome<>'later' THEN
      UPDATE app_internal.outbox SET completed_at=clock_timestamp(),attempts=attempts+1
        WHERE event_id=job.event_id;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('delivered',ids,'delivered_count',cardinality(ids),
    'paused',(SELECT count(*) FROM special_moments.love_letters l WHERE l.state='scheduled'
      AND (p_author IS NULL OR l.author_id=p_author) AND l.scheduled_at<=app_internal.m08_now()
      AND app_internal.m08_reveal_policy(l.space_id)<>'Allowed'),'failed',failed);
END $$;

CREATE OR REPLACE FUNCTION app_internal.process_due_letters(p_session text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(p_session);
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  RETURN app_internal.m08_run_letters(actor);
END $$;

-- Notification dispatch is separate from delivery and can be retried.
CREATE FUNCTION app_internal.m08_letter_notices()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE job record; sent integer:=0;
BEGIN
  FOR job IN SELECT o.event_id,o.source_id,l.space_id,l.recipient_id,l.delivered_revision,o.source_revision
    FROM app_internal.outbox o JOIN special_moments.love_letters l ON l.id=o.source_id
    WHERE o.source_module='M08' AND o.event_type='letter.delivered' AND o.completed_at IS NULL
      AND o.available_at<=app_internal.m08_now() AND l.state='delivered'
    ORDER BY o.available_at,o.event_id LIMIT 50 FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      IF job.source_revision=job.delivered_revision AND app_internal.m08_lock_pair(job.space_id)
         AND EXISTS (SELECT FROM account_platform.resource_grants g
           JOIN account_platform.resources r ON r.id=g.resource_id AND r.deleted_at IS NULL
           WHERE g.resource_id=job.source_id AND g.grantee_id=job.recipient_id
             AND g.space_id=job.space_id AND g.revoked_at IS NULL FOR SHARE OF g,r) THEN
        INSERT INTO account_platform.notifications(recipient_id,space_id,notification_type,
          source_module,source_id,title_key,link_href,dedup_key)
        VALUES(job.recipient_id,job.space_id,'m08_letter_delivered','M08',job.source_id,
          'Bạn có thư mới','/special-moments','m08:letter:'||job.source_id)
        ON CONFLICT DO NOTHING;
        IF FOUND THEN sent:=sent+1; END IF;
      END IF;
      UPDATE app_internal.outbox SET completed_at=clock_timestamp(),attempts=attempts+1
        WHERE event_id=job.event_id;
    EXCEPTION WHEN OTHERS THEN
      UPDATE app_internal.outbox SET attempts=attempts+1,available_at=clock_timestamp()+interval '1 minute'
        WHERE event_id=job.event_id;
    END;
  END LOOP;
  RETURN sent;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_enqueue_letter(),app_internal.m08_letter_body_guard(),
  app_internal.m08_lock_pair(uuid),app_internal.m08_deliver_letter(uuid,bigint,uuid),
  app_internal.m08_run_letters(uuid,uuid),app_internal.m08_letter_notices() FROM PUBLIC;

CREATE FUNCTION app_internal.m08_letter_action(p_session text,p_command uuid,p_id uuid,
  p_action text,p_recipient uuid,p_version bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(p_session); item special_moments.love_letters;
  prior app_internal.command_receipts; fingerprint text; target uuid; result text;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_action IS NULL
    OR p_action NOT IN ('send','retry','archive') OR p_version IS NULL THEN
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
  IF p_action<>'archive' THEN PERFORM app_internal.m08_run_letters(actor,p_id); END IF;
  SELECT state INTO result FROM special_moments.love_letters WHERE id=p_id;
  RETURN jsonb_build_object('id',p_id,'state',result);
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_letter_action(text,uuid,uuid,text,uuid,bigint) FROM PUBLIC;

-- A replay is a new read: lock the current grant before returning any bytes.
CREATE OR REPLACE FUNCTION app_internal.open_letter(p_session text,p_command uuid,p_id uuid)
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
  PERFORM FROM account_platform.resource_grants g
    JOIN account_platform.resources r ON r.id=g.resource_id AND r.deleted_at IS NULL
    WHERE g.resource_id=p_id AND g.grantee_id=actor AND g.revoked_at IS NULL
      AND app_internal.m08_reveal_policy(g.space_id)='Allowed' FOR SHARE OF g,r;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_session,p_id) THEN
    RAISE EXCEPTION 'letter denied' USING ERRCODE='42501';
  END IF;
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
