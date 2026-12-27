-- QA-M08-17: a stale editor must clear protected content on a permission
-- error. Do not treat a revoked grant as a malformed editor field.
CREATE OR REPLACE FUNCTION app_internal.update_moment(p_session text,p_command uuid,p_id uuid,p_title text,
  p_body text,p_occurred_on date,p_occurred_time time without time zone,p_timezone text,
  p_state text,p_expected_version bigint)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item special_moments.moments%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_expected_version IS NULL OR p_expected_version<1
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR coalesce(length(p_body),0)>20000
    OR p_occurred_on IS NULL OR p_state NOT IN ('draft','published','archived')
    OR (p_state='archived' AND p_expected_version IS NULL)
    OR (p_timezone IS NOT NULL AND (p_occurred_time IS NULL OR NOT EXISTS(
      SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone))) THEN
    RAISE EXCEPTION 'invalid moment update' USING ERRCODE='22023';
  END IF;
  IF NOT app_internal.m08_can_edit(p_session,p_id) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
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
