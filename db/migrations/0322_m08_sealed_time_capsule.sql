-- One sealed text item and one recipient per Capsule in the M05 integration.
-- The immutable row is the manifest and snapshot. Eligibility is derived on
-- every access so missed jobs, stale links and notification delivery cannot unlock it.
CREATE TABLE special_moments.time_capsules (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL,
  recipient_id uuid NOT NULL,
  space_id uuid NOT NULL,
  anniversary_id uuid REFERENCES couple_calendar.anniversaries(id),
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
  content text NOT NULL CHECK (length(content)<=12000 AND content ~ '[^[:space:]]'),
  unlock_at timestamptz NOT NULL CHECK (isfinite(unlock_at)),
  timezone text NOT NULL,
  sealed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  opened_at timestamptz,
  revoked_at timestamptz,
  cancelled_at timestamptz,
  FOREIGN KEY (id,owner_id) REFERENCES account_platform.resources(id,owner_id),
  FOREIGN KEY (space_id,owner_id) REFERENCES account_platform.couple_memberships(space_id,account_id),
  FOREIGN KEY (space_id,recipient_id) REFERENCES account_platform.couple_memberships(space_id,account_id),
  CHECK (owner_id<>recipient_id AND sealed_at<unlock_at),
  CHECK (opened_at IS NULL OR opened_at>=unlock_at),
  CHECK (cancelled_at IS NULL OR (cancelled_at<unlock_at AND opened_at IS NULL))
);
ALTER TABLE special_moments.time_capsules ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.time_capsules FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.time_capsules FROM PUBLIC;
CREATE INDEX m08_recipient_due ON special_moments.time_capsules(recipient_id,unlock_at)
  WHERE revoked_at IS NULL AND cancelled_at IS NULL;

CREATE FUNCTION app_internal.guard_time_capsule_snapshot()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF (NEW.id,NEW.owner_id,NEW.recipient_id,NEW.space_id,NEW.anniversary_id,NEW.title,
      NEW.content,NEW.unlock_at,NEW.timezone,NEW.sealed_at) IS DISTINCT FROM
     (OLD.id,OLD.owner_id,OLD.recipient_id,OLD.space_id,OLD.anniversary_id,OLD.title,
      OLD.content,OLD.unlock_at,OLD.timezone,OLD.sealed_at)
     OR OLD.cancelled_at IS NOT NULL OR OLD.revoked_at IS NOT NULL
     OR (OLD.opened_at IS NOT NULL AND NEW.opened_at IS DISTINCT FROM OLD.opened_at) THEN
    RAISE EXCEPTION 'sealed capsule is immutable' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END
$$;
CREATE TRIGGER immutable_capsule BEFORE UPDATE ON special_moments.time_capsules
  FOR EACH ROW EXECUTE FUNCTION app_internal.guard_time_capsule_snapshot();

CREATE FUNCTION app_internal.register_time_capsule(
  p_session_hash text,p_command uuid,p_recipient uuid,p_anniversary uuid,
  p_title text,p_content text,p_unlock_at timestamptz,p_timezone text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; target_space uuid; prior app_internal.command_receipts%ROWTYPE;
  fingerprint text; capsule uuid:=gen_random_uuid();
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF p_command IS NULL OR p_recipient IS NULL OR p_title IS NULL OR p_content IS NULL
    OR p_unlock_at IS NULL OR NOT isfinite(p_unlock_at) OR p_timezone IS NULL
    OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR p_title !~ '[^[:space:]]'
    OR length(p_content)>12000 OR p_content !~ '[^[:space:]]'
    OR NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone) THEN
    RAISE EXCEPTION 'invalid capsule' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  IF app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_recipient,p_anniversary,btrim(p_title),p_content,extract(epoch FROM p_unlock_at),p_timezone
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.seal' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT s.id INTO target_space FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships a ON a.space_id=s.id AND a.account_id=actor
    JOIN account_platform.couple_memberships b ON b.space_id=s.id AND b.account_id=p_recipient
    JOIN account_platform.accounts partner ON partner.id=b.account_id AND partner.state='active'
    WHERE s.state='active' AND actor<>p_recipient;
  IF target_space IS NULL OR app_internal.lock_active_space_write(p_session_hash,target_space) IS DISTINCT FROM actor
    OR NOT EXISTS(SELECT 1 FROM account_platform.accounts WHERE id=p_recipient AND state='active')
    OR (p_anniversary IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM couple_calendar.anniversaries a WHERE a.id=p_anniversary
      AND app_internal.can_read_resource(p_session_hash,a.id)
  )) THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF p_unlock_at<=clock_timestamp() THEN RAISE EXCEPTION 'invalid time' USING ERRCODE='22023'; END IF;
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(capsule,'M08','time_capsule',actor,'conditional');
  INSERT INTO special_moments.time_capsules(
    id,owner_id,recipient_id,space_id,anniversary_id,title,content,unlock_at,timezone
  ) VALUES(capsule,actor,p_recipient,target_space,p_anniversary,btrim(p_title),p_content,p_unlock_at,p_timezone);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.seal',fingerprint,capsule);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M08','capsule.seal',capsule);
  RETURN capsule;
END
$$;

CREATE FUNCTION app_internal.available_time_capsules(p_session_hash text,p_id uuid DEFAULT NULL)
RETURNS TABLE(id uuid,anniversary_id uuid,opened boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT c.id,CASE WHEN app_internal.can_read_resource(p_session_hash,c.anniversary_id)
                   THEN c.anniversary_id END,c.opened_at IS NOT NULL
    FROM special_moments.time_capsules c
    JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL AND r.access_mode='conditional'
    JOIN account_platform.couple_spaces s ON s.id=c.space_id AND s.state='active'
    JOIN account_platform.accounts a ON a.id=c.owner_id AND a.state='active'
    WHERE c.recipient_id=app_internal.session_actor(p_session_hash)
      AND (p_id IS NULL OR c.id=p_id) AND c.cancelled_at IS NULL AND c.revoked_at IS NULL
      AND c.unlock_at<=statement_timestamp()
    ORDER BY c.unlock_at,c.id
$$;

-- Open, cancel and revoke share the same row lock. No retry can restore access.
CREATE FUNCTION app_internal.act_on_time_capsule(p_session_hash text,p_id uuid,p_action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; item special_moments.time_capsules%ROWTYPE; action_id uuid:=gen_random_uuid();
  result jsonb; acted_at timestamptz;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO item FROM special_moments.time_capsules c
    WHERE c.id=p_id AND CASE WHEN p_action='open' THEN c.recipient_id ELSE c.owner_id END=actor
    FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF p_action='open' THEN
    IF app_internal.lock_active_space_write(p_session_hash,item.space_id) IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  ELSE
    -- A creator may still withdraw access while the space is frozen.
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
      result:=jsonb_build_object('opened',true,'title',item.title,'content',item.content);
      IF item.opened_at IS NOT NULL THEN RETURN result; END IF;
      UPDATE special_moments.time_capsules SET opened_at=acted_at WHERE id=p_id;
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
END
$$;

REVOKE ALL ON FUNCTION app_internal.register_time_capsule(text,uuid,uuid,uuid,text,text,timestamptz,text),
  app_internal.available_time_capsules(text,uuid),app_internal.act_on_time_capsule(text,uuid,text),
  app_internal.guard_time_capsule_snapshot() FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.register_time_capsule(text,uuid,uuid,uuid,text,text,timestamptz,text),
      app_internal.available_time_capsules(text,uuid),app_internal.act_on_time_capsule(text,uuid,text)
      TO ourspace_runtime;
  END IF;
END
$runtime$;
