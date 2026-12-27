-- Restoring a trashed resource must never resume an old schedule or revive a grant.
CREATE OR REPLACE FUNCTION app_internal.m08_trash_resource(p_session text,p_command uuid,p_resource uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  res account_platform.resources%ROWTYPE; title_value text; trash_id uuid; letter_state text; capsule_state text;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_resource IS NULL THEN
    RAISE EXCEPTION 'invalid trash command' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_resource)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'trash.item.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'trash command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO res FROM account_platform.resources WHERE id=p_resource AND module='M08'
    AND owner_id=actor AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'trash denied' USING ERRCODE='42501'; END IF;
  IF res.kind='letter' THEN
    SELECT state INTO letter_state FROM special_moments.love_letters WHERE id=p_resource FOR UPDATE;
    IF letter_state NOT IN ('draft','cancelled') THEN RAISE EXCEPTION 'delivered letter retained' USING ERRCODE='23514'; END IF;
    SELECT title INTO title_value FROM special_moments.love_letters WHERE id=p_resource;
  ELSIF res.kind='time_capsule' THEN
    SELECT state INTO capsule_state FROM special_moments.time_capsules WHERE id=p_resource FOR UPDATE;
    IF capsule_state='sealed' THEN RAISE EXCEPTION 'sealed capsule retained' USING ERRCODE='23514'; END IF;
    SELECT title INTO title_value FROM special_moments.time_capsules WHERE id=p_resource;
  ELSIF res.kind='moment' THEN
    SELECT title INTO title_value FROM special_moments.moments WHERE id=p_resource;
  ELSIF res.kind='collection' THEN
    SELECT title INTO title_value FROM special_moments.collections WHERE id=p_resource;
  ELSIF res.kind='milestone' THEN
    SELECT title INTO title_value FROM special_moments.milestones WHERE id=p_resource;
  ELSIF res.kind='surprise' THEN
    SELECT title INTO title_value FROM special_moments.secret_surprises WHERE id=p_resource AND state='cancelled' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'cancel first' USING ERRCODE='23514'; END IF;
  ELSE
    RAISE EXCEPTION 'trash kind unsupported' USING ERRCODE='22023';
  END IF;
  IF title_value IS NULL OR length(btrim(title_value))=0 THEN title_value:='M08'; END IF;
  INSERT INTO account_platform.trashed_items(owner_id,space_id,source_module,source_type,source_id,title_key,expires_at)
    VALUES(actor,NULL,'M08',res.kind,p_resource,left(btrim(title_value),200),
      clock_timestamp()+interval '30 days') RETURNING id INTO trash_id;
  UPDATE account_platform.resources SET deleted_at=clock_timestamp(),version=version+1 WHERE id=p_resource;
  UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
    WHERE resource_id=p_resource AND revoked_at IS NULL;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','trash.item.create',fingerprint,trash_id);
  PERFORM app_internal.m08_audit(actor,p_command,'trash.item.create',p_resource);
  RETURN trash_id;
END $$;

CREATE FUNCTION app_internal.m08_check_live_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  PERFORM FROM account_platform.resources WHERE id=NEW.id AND deleted_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF NEW.state IN ('scheduled','sealed','revealed') AND NOT app_internal.m08_lock_pair(NEW.space_id) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_check_live_transition() FROM PUBLIC;
CREATE TRIGGER m08_live_letter BEFORE UPDATE OF state ON special_moments.love_letters
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_check_live_transition();
CREATE TRIGGER m08_live_surprise BEFORE UPDATE OF state ON special_moments.secret_surprises
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_check_live_transition();
CREATE TRIGGER m08_live_seal BEFORE UPDATE OF state ON special_moments.time_capsules
  FOR EACH ROW WHEN (NEW.state='sealed' AND OLD.state<>'sealed')
  EXECUTE FUNCTION app_internal.m08_check_live_transition();
