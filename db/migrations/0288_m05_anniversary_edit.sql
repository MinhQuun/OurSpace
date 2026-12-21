CREATE FUNCTION app_internal.update_anniversary_original_date(
  p_session_hash text,p_command uuid,p_anniversary uuid,p_version bigint,p_original_date date
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  owner uuid;
  current_version bigint;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_anniversary IS NULL OR p_version IS NULL
    OR p_original_date IS NULL THEN
    RAISE EXCEPTION 'invalid anniversary update' USING ERRCODE='22023';
  END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_anniversary,p_version,p_original_date)::text,'UTF8')),'hex');
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'anniversary.update_original_date' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'anniversary command conflict' USING ERRCODE='22023';
    END IF;
    RETURN (SELECT a.version FROM couple_calendar.anniversaries a WHERE a.id=prior.result_ref);
  END IF;

  SELECT a.owner_id,a.version INTO owner,current_version
    FROM couple_calendar.anniversaries a
    JOIN account_platform.resources r ON r.id=a.id AND r.deleted_at IS NULL
    WHERE a.id=p_anniversary AND r.module='M05' AND r.kind='anniversary'
      AND (a.owner_id=actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id=s.id
        WHERE g.resource_id=a.id AND g.grantee_id=actor AND g.revoked_at IS NULL
          AND g.role='editor'
          AND (s.state='active' OR (s.state IN ('disconnecting','frozen') AND d.processing_until>statement_timestamp()))
      ))
    FOR UPDATE OF a;
  IF NOT FOUND THEN RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501'; END IF;
  IF current_version<>p_version THEN RAISE EXCEPTION 'anniversary version conflict' USING ERRCODE='40001'; END IF;
  UPDATE couple_calendar.anniversaries SET original_date=p_original_date,
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_anniversary;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','anniversary.update_original_date',fingerprint,p_anniversary);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','anniversary.update_original_date',p_anniversary);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_anniversary,current_version+1,'anniversary.original_date_updated');
  RETURN current_version+1;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.update_anniversary_original_date(text,uuid,uuid,bigint,date) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.update_anniversary_original_date(text,uuid,uuid,bigint,date) TO ourspace_runtime;
  END IF;
END
$runtime$;
