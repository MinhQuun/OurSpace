-- Both the M10 trash center and M08 update the same row. Validate the
-- original trash record and lock its source before acknowledging the change.
CREATE FUNCTION app_internal.m08_apply_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE checked timestamptz;
BEGIN
  IF NEW.state=OLD.state THEN RETURN NEW; END IF;
  IF OLD.state<>'trashed' OR NEW.state NOT IN ('restored','purged') THEN
    RAISE EXCEPTION 'invalid trash transition' USING ERRCODE='23505';
  END IF;
  PERFORM FROM account_platform.resources WHERE id=OLD.source_id AND owner_id=OLD.owner_id
    AND kind=OLD.source_type AND module='M08' AND deleted_at IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unavailable' USING ERRCODE='23505'; END IF;
  checked:=clock_timestamp();
  IF NEW.state='purged' THEN
    IF checked<greatest(OLD.expires_at,OLD.trashed_at+interval '720 hours') THEN
      RAISE EXCEPTION 'retention active' USING ERRCODE='23505';
    END IF;
    -- Expiry closes the restore window, not an authorization for full erasure.
    RETURN NEW;
  END IF;
  IF checked>=OLD.expires_at THEN RAISE EXCEPTION 'restore expired' USING ERRCODE='23505'; END IF;
  IF OLD.source_type='time_capsule' THEN
    PERFORM FROM special_moments.time_capsules c
      WHERE c.id=OLD.source_id AND c.owner_id=OLD.owner_id
        AND (c.state IN ('draft','ready') OR (c.state='sealed' AND c.cancelled_at IS NOT NULL
          AND (c.content IS NOT NULL OR EXISTS (
            SELECT FROM special_moments.time_capsule_snapshots s
            WHERE s.capsule_id=c.id AND s.original_unlock_at=c.unlock_at
              AND s.sealed_version=c.version-1 AND s.manifest=(s.snapshot->'items')
              AND s.sha256=encode(sha256(convert_to(s.snapshot::text,'UTF8')),'hex')
          )))) FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'unavailable' USING ERRCODE='23505'; END IF;
  ELSIF OLD.source_type='letter' AND NOT EXISTS (SELECT FROM special_moments.love_letters
      WHERE id=OLD.source_id AND state IN ('draft','cancelled')) THEN
    RAISE EXCEPTION 'unavailable' USING ERRCODE='23505';
  ELSIF OLD.source_type='surprise' AND NOT EXISTS (SELECT FROM special_moments.secret_surprises
      WHERE id=OLD.source_id AND state='cancelled') THEN
    RAISE EXCEPTION 'unavailable' USING ERRCODE='23505';
  END IF;
  UPDATE account_platform.resource_grants SET revoked_at=checked
    WHERE resource_id=OLD.source_id AND revoked_at IS NULL;
  UPDATE account_platform.resources SET deleted_at=NULL,version=version+1 WHERE id=OLD.source_id;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_apply_trash_transition() FROM PUBLIC;
CREATE TRIGGER trashed_items_apply_m08_transition AFTER UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (OLD.source_module='M08') EXECUTE FUNCTION app_internal.m08_apply_trash_transition();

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
    SELECT state,title INTO capsule_state,title_value FROM special_moments.time_capsules
      WHERE id=p_resource AND (state IN ('draft','ready') OR (state='sealed' AND cancelled_at IS NOT NULL))
      FOR UPDATE;
    IF NOT FOUND OR EXISTS(SELECT FROM special_moments.time_capsule_collaborators WHERE capsule_id=p_resource)
      THEN RAISE EXCEPTION 'shared or active capsule retained' USING ERRCODE='23514'; END IF;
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
      clock_timestamp()+interval '720 hours') RETURNING id INTO trash_id;
  UPDATE account_platform.resources SET deleted_at=clock_timestamp(),version=version+1 WHERE id=p_resource;
  UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
    WHERE resource_id=p_resource AND revoked_at IS NULL;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','trash.item.create',fingerprint,trash_id);
  PERFORM app_internal.m08_audit(actor,p_command,'trash.item.create',p_resource);
  RETURN trash_id;
END $$;

CREATE OR REPLACE FUNCTION app_internal.m08_restore_trash(p_session text,p_command uuid,p_trash uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; t account_platform.trashed_items%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_trash IS NULL THEN
    RAISE EXCEPTION 'invalid restore' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_trash)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'trash.item.restore' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'trash command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO t FROM account_platform.trashed_items WHERE id=p_trash AND owner_id=actor AND source_module='M08'
    AND state='trashed' AND expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'trash item unavailable' USING ERRCODE='23505'; END IF;
  UPDATE account_platform.trashed_items SET state='restored' WHERE id=p_trash;
  -- The transition trigger restores the resource for both M08 and M10.
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','trash.item.restore',fingerprint,p_trash);
  PERFORM app_internal.m08_audit(actor,p_command,'trash.item.restore',t.source_id);
  RETURN p_trash;
END $$;
