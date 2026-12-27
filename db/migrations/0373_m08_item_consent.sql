-- D35 / DEC-02: M08 never transitions the relationship or reuses old grants.
-- The original M10 lifecycle (0028) remains authoritative. A new pairing
-- has its own space ID, membership, credentials and origin.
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
        OR (OLD.state='archived' AND NEW.state='closed')) THEN
      RAISE EXCEPTION 'invalid couple space transition' USING ERRCODE='23514';
    END IF;
    NEW.version:=OLD.version+1;
  END IF;
  RETURN NEW;
END $$;

DROP FUNCTION app_internal.m08_consent_reconnect(text,uuid,uuid,boolean);
DROP FUNCTION app_internal.m08_reconnect_ready(uuid);
-- Historical space-level approvals cannot satisfy any item-level gate.
ALTER TABLE special_moments.reconnect_consents
  ADD COLUMN resource_id uuid REFERENCES account_platform.resources(id),
  ADD COLUMN revision bigint CHECK (revision>0),
  ADD UNIQUE (space_id,resource_id,revision,account_id);

CREATE OR REPLACE FUNCTION app_internal.m08_reveal_policy(p_space uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN 2=(SELECT count(*) FROM account_platform.couple_memberships m
    JOIN account_platform.couple_spaces s ON s.id=m.space_id AND s.state='active'
    JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
    WHERE m.space_id=p_space AND NOT EXISTS (
      SELECT FROM account_platform.space_disconnects d WHERE d.space_id=m.space_id
    )) THEN 'Allowed' ELSE 'PausedDueToDisconnect' END
$$;

-- Only the same two active accounts, paired again AFTER disconnection.
CREATE FUNCTION app_internal.m08_new_pair(p_origin uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT s.id FROM account_platform.space_disconnects d
  JOIN account_platform.couple_spaces old ON old.id=d.space_id AND old.state='frozen'
  JOIN account_platform.couple_spaces s ON s.id<>d.space_id AND s.created_at>=d.initiated_at
  WHERE d.space_id=p_origin AND app_internal.m08_reveal_policy(s.id)='Allowed'
    AND 2=(SELECT count(*) FROM account_platform.couple_memberships a
      JOIN account_platform.couple_memberships b ON a.account_id=b.account_id
      WHERE a.space_id=p_origin AND b.space_id=s.id)
$$;

CREATE FUNCTION app_internal.m08_capsule_space(p_id uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN app_internal.m08_reveal_policy(c.space_id)='Allowed' THEN c.space_id
    WHEN NOT EXISTS (
      SELECT c.owner_id
      UNION SELECT t.collaborator_id FROM special_moments.time_capsule_collaborators t
        WHERE t.capsule_id=c.id
      EXCEPT SELECT a.account_id FROM special_moments.reconnect_consents a
        WHERE a.space_id=app_internal.m08_new_pair(c.space_id)
          AND a.resource_id=c.id AND a.revision=c.version
    ) THEN app_internal.m08_new_pair(c.space_id) END
  FROM special_moments.time_capsules c
  JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL AND r.access_mode='conditional'
  WHERE c.id=p_id AND c.state='sealed' AND c.cancelled_at IS NULL AND c.revoked_at IS NULL
    AND c.sealed_at IS NOT NULL AND c.unlock_at IS NOT NULL
    AND (c.content IS NOT NULL OR EXISTS (
      SELECT FROM special_moments.time_capsule_snapshots v
      WHERE v.capsule_id=c.id AND v.sealed_version=c.version AND v.original_unlock_at=c.unlock_at
        AND jsonb_array_length(v.manifest)>0 AND v.snapshot->'items'=v.manifest
        AND v.sha256=encode(sha256(convert_to(v.snapshot::text,'UTF8')),'hex')
    ))
$$;

-- Return only pending items the caller is entitled to approve, never a
-- recipient's unrevealed secret, even in counts.
CREATE FUNCTION app_internal.m08_pending_resume(p_session text)
RETURNS TABLE(id uuid,kind text,revision bigint,target_space uuid,confirmed boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  WITH me AS (SELECT app_internal.session_actor(p_session) actor),
  pending AS (
    SELECT l.id,'letter' kind,l.version,l.space_id FROM special_moments.love_letters l,me
      WHERE l.author_id=me.actor AND l.state='scheduled' AND l.cancelled_at IS NULL
    UNION ALL SELECT s.id,'surprise',s.version,s.space_id FROM special_moments.secret_surprises s,me
      WHERE s.owner_id=me.actor AND s.state='scheduled' AND s.cancelled_at IS NULL
    UNION ALL SELECT c.id,'capsule',c.version,c.space_id FROM special_moments.time_capsules c,me
      WHERE c.state='sealed' AND c.cancelled_at IS NULL AND c.revoked_at IS NULL
        AND app_internal.m08_capsule_space(c.id) IS NULL
        AND (c.owner_id=me.actor OR EXISTS (
          SELECT FROM special_moments.time_capsule_collaborators t
          WHERE t.capsule_id=c.id AND t.collaborator_id=me.actor))
  )
  SELECT p.id,p.kind,p.version,app_internal.m08_new_pair(p.space_id),EXISTS(
    SELECT FROM special_moments.reconnect_consents a
    WHERE a.resource_id=p.id AND a.revision=p.version AND a.account_id=me.actor
      AND a.space_id=app_internal.m08_new_pair(p.space_id))
  FROM pending p JOIN account_platform.resources r ON r.id=p.id AND r.deleted_at IS NULL,me
  WHERE app_internal.m08_new_pair(p.space_id) IS NOT NULL
$$;

CREATE FUNCTION app_internal.m08_resume_item(p_session text,p_command uuid,p_id uuid,
  p_revision bigint,p_target uuid,p_confirmed boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; candidate record; prior app_internal.command_receipts%ROWTYPE;
  fingerprint text; allowed boolean;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_confirmed IS DISTINCT FROM true OR p_command IS NULL
    OR p_id IS NULL OR p_revision IS NULL OR p_target IS NULL
    OR app_internal.lock_active_space_write(p_session,p_target) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,p_revision,p_target)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'item.resume' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='40001';
    END IF;
    RETURN jsonb_build_object('recorded',true,'replay',true);
  END IF;
  SELECT * INTO candidate FROM app_internal.m08_pending_resume(p_session) p
    WHERE p.id=p_id AND p.revision=p_revision AND p.target_space=p_target;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF candidate.kind='capsule' THEN
    PERFORM FROM special_moments.time_capsules WHERE id=p_id FOR UPDATE;
  ELSIF candidate.kind='letter' THEN
    PERFORM FROM special_moments.love_letters WHERE id=p_id FOR UPDATE;
  ELSE
    PERFORM FROM special_moments.secret_surprises WHERE id=p_id FOR UPDATE;
  END IF;
  PERFORM FROM account_platform.resources WHERE id=p_id AND deleted_at IS NULL FOR SHARE;
  IF NOT FOUND OR NOT EXISTS (SELECT FROM app_internal.m08_pending_resume(p_session) p
      WHERE p.id=p_id AND p.revision=p_revision AND p.target_space=p_target) THEN
    RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
  END IF;
  INSERT INTO special_moments.reconnect_consents(space_id,account_id,command_id,resource_id,revision)
    VALUES(p_target,actor,p_command,p_id,p_revision) ON CONFLICT DO NOTHING;
  IF candidate.kind='letter' THEN
    UPDATE special_moments.love_letters SET space_id=p_target,version=version+1,updated_at=clock_timestamp()
      WHERE id=p_id AND author_id=actor AND state='scheduled' AND version=p_revision
        AND app_internal.m08_member_space(actor,recipient_id)=p_target;
    allowed:=FOUND;
  ELSIF candidate.kind='surprise' THEN
    UPDATE special_moments.secret_surprises SET space_id=p_target,version=version+1,updated_at=clock_timestamp()
      WHERE id=p_id AND owner_id=actor AND state='scheduled' AND version=p_revision
        AND app_internal.m08_member_space(actor,recipient_id)=p_target;
    allowed:=FOUND;
  ELSE
    allowed:=coalesce(app_internal.m08_capsule_space(p_id)=p_target,false);
  END IF;
  IF NOT allowed AND candidate.kind<>'capsule' THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','item.resume',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'item.resume',p_id);
  RETURN jsonb_build_object('recorded',true,'resumed',allowed);
END $$;

REVOKE ALL ON FUNCTION app_internal.m08_new_pair(uuid),app_internal.m08_capsule_space(uuid),
  app_internal.m08_pending_resume(text),app_internal.m08_resume_item(text,uuid,uuid,bigint,uuid,boolean),
  app_internal.m08_reveal_policy(uuid) FROM PUBLIC;

-- Authoritative PostgreSQL time. No clock parameters or session overrides.
CREATE FUNCTION app_internal.m08_now() RETURNS timestamptz
LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
  SELECT clock_timestamp()
$$;
REVOKE ALL ON FUNCTION app_internal.m08_now() FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.available_time_capsules(p_session_hash text,p_id uuid DEFAULT NULL)
RETURNS TABLE(id uuid,anniversary_id uuid,opened boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT c.id,
    CASE WHEN app_internal.can_read_resource(p_session_hash,c.anniversary_id) THEN c.anniversary_id END,
    (coalesce((SELECT r.opened_at FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id=c.id AND r.recipient_id=app_internal.session_actor(p_session_hash)),c.opened_at) IS NOT NULL)
  FROM special_moments.time_capsules c
  JOIN account_platform.resources res ON res.id=c.id AND res.deleted_at IS NULL AND res.access_mode='conditional'
  JOIN account_platform.couple_spaces s ON s.id=app_internal.m08_capsule_space(c.id) AND s.state='active'
  JOIN account_platform.accounts a ON a.id=c.owner_id AND a.state='active'
  WHERE (p_id IS NULL OR c.id=p_id) AND c.cancelled_at IS NULL AND c.revoked_at IS NULL
    AND c.unlock_at<=app_internal.m08_now()
    AND app_internal.m08_reveal_policy(s.id)='Allowed'
    AND EXISTS (SELECT FROM account_platform.couple_memberships cm
      WHERE cm.space_id=s.id AND cm.account_id=app_internal.session_actor(p_session_hash))
    AND (exists(SELECT 1 FROM special_moments.time_capsule_recipients r
          WHERE r.capsule_id=c.id AND r.recipient_id=app_internal.session_actor(p_session_hash))
      OR (c.content IS NOT NULL AND NOT exists(SELECT 1 FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=c.id)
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
      WHERE c.id=p_id AND (c.owner_id=actor OR (p_action='cancel' AND EXISTS (
        SELECT FROM special_moments.time_capsule_collaborators tc
          WHERE tc.capsule_id=c.id AND tc.collaborator_id=actor))) FOR UPDATE;
  END IF;
  IF NOT FOUND OR item.state<>'sealed' THEN RETURN NULL; END IF;
  IF p_action='open' THEN
    IF app_internal.m08_capsule_space(item.id) IS NULL THEN RETURN NULL; END IF;
    IF app_internal.lock_active_space_write(p_session_hash,app_internal.m08_capsule_space(item.id))
        IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  ELSE
    PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id=actor AND token_hash=p_session_hash
      AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
  END IF;
  IF app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  acted_at:=app_internal.m08_now();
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
      IF EXISTS (SELECT FROM special_moments.time_capsule_collaborators WHERE capsule_id=p_id) THEN
        IF app_internal.m08_capsule_space(p_id) IS NULL THEN RETURN NULL; END IF;
        PERFORM app_internal.lock_active_space_write(p_session_hash,app_internal.m08_capsule_space(p_id));
        INSERT INTO special_moments.time_capsule_cancel_confirmations(capsule_id,collaborator_id,command_id)
          VALUES(p_id,actor,action_id) ON CONFLICT DO NOTHING;
        IF EXISTS (
          SELECT item.owner_id
          UNION SELECT collaborator_id FROM special_moments.time_capsule_collaborators WHERE capsule_id=p_id
          EXCEPT SELECT collaborator_id FROM special_moments.time_capsule_cancel_confirmations WHERE capsule_id=p_id
        ) THEN
          RETURN jsonb_build_object('cancelled',false,'pendingConsent',true);
        END IF;
      END IF;
      IF app_internal.m08_now()>=item.unlock_at THEN RETURN NULL; END IF;
      UPDATE special_moments.time_capsules SET cancelled_at=acted_at WHERE id=p_id;
    WHEN 'revoke' THEN
      result:='{"revoked":true}';
      IF item.revoked_at IS NOT NULL THEN RETURN result; END IF;
      IF item.cancelled_at IS NOT NULL OR EXISTS (
        SELECT FROM special_moments.time_capsule_collaborators WHERE capsule_id=p_id
      ) THEN RETURN NULL; END IF;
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

-- Serialise child writes with Seal, including writes which passed a stale
-- check before waiting on the parent lock.
CREATE FUNCTION app_internal.m08_guard_capsule_child()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE current_state text;
BEGIN
  SELECT state INTO current_state FROM special_moments.time_capsules
    WHERE id=coalesce(NEW.capsule_id,OLD.capsule_id) FOR UPDATE;
  IF current_state IN ('draft','ready') THEN RETURN coalesce(NEW,OLD); END IF;
  IF TG_TABLE_NAME='time_capsule_recipients' AND TG_OP='UPDATE' THEN
    IF (NEW.capsule_id,NEW.recipient_id,NEW.created_at) IS NOT DISTINCT FROM
       (OLD.capsule_id,OLD.recipient_id,OLD.created_at)
       AND (OLD.opened_at IS NULL OR OLD.opened_at IS NOT DISTINCT FROM NEW.opened_at) THEN RETURN NEW; END IF;
  END IF;
  RAISE EXCEPTION 'capsule no longer editable' USING ERRCODE='40001';
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_guard_capsule_child() FROM PUBLIC;
CREATE TRIGGER guard_sealed_items BEFORE INSERT OR UPDATE OR DELETE ON special_moments.time_capsule_items
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_guard_capsule_child();
CREATE TRIGGER guard_sealed_recipients BEFORE INSERT OR UPDATE OR DELETE ON special_moments.time_capsule_recipients
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_guard_capsule_child();
CREATE TRIGGER guard_sealed_collaborators BEFORE INSERT OR UPDATE OR DELETE ON special_moments.time_capsule_collaborators
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_guard_capsule_child();
CREATE TRIGGER guard_sealed_confirmations BEFORE INSERT OR UPDATE OR DELETE ON special_moments.time_capsule_confirmations
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_guard_capsule_child();
