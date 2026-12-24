-- Preserve existing command hashes, function grants and original result revisions.
CREATE OR REPLACE FUNCTION app_internal.register_anniversary(
  p_session_hash text,p_command uuid,p_name text,p_type text,p_original_date date,
  p_reference_timezone text,p_yearly boolean,p_feb_29_policy text,p_counter_mode text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  anniversary_id uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_name IS NULL OR p_type IS NULL
    OR p_original_date IS NULL OR p_reference_timezone IS NULL OR p_yearly IS NULL
    OR p_feb_29_policy IS NULL OR p_counter_mode IS NULL THEN
    RAISE EXCEPTION 'invalid anniversary' USING ERRCODE='22023';
  END IF;
  IF length(btrim(p_name)) NOT BETWEEN 1 AND 120
    OR length(btrim(p_type)) NOT BETWEEN 1 AND 60
    OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_reference_timezone)
    OR p_feb_29_policy NOT IN ('feb_28','mar_1')
    OR p_counter_mode NOT IN ('elapsed','ordinal') THEN
    RAISE EXCEPTION 'invalid anniversary fields' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE account_id=actor AND token_hash=p_session_hash
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND OR app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id=actor
      AND token_hash=p_session_hash AND expires_at>clock_timestamp() AND revoked_at IS NULL) THEN
    RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501';
  END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    btrim(p_name),btrim(p_type),p_original_date,p_reference_timezone,p_yearly,
    p_feb_29_policy,p_counter_mode
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'anniversary.register' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'anniversary command conflict' USING ERRCODE='22023';
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id=prior.result_ref
      AND owner_id=actor AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash,prior.result_ref)
      OR NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id=actor
        AND token_hash=p_session_hash AND expires_at>clock_timestamp() AND revoked_at IS NULL) THEN
      RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501';
    END IF;
    RETURN prior.result_ref;
  END IF;
  anniversary_id:=gen_random_uuid();
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(anniversary_id,'M05','anniversary',actor,'standard');
  INSERT INTO couple_calendar.anniversaries(
    id,owner_id,name,anniversary_type,original_date,reference_timezone,yearly,feb_29_policy,counter_mode
  ) VALUES (
    anniversary_id,actor,btrim(p_name),btrim(p_type),p_original_date,p_reference_timezone,
    p_yearly,p_feb_29_policy,p_counter_mode
  );
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','anniversary.register',fingerprint,anniversary_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','anniversary.register',anniversary_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',anniversary_id,1,'anniversary.registered');
  RETURN anniversary_id;
END;
$function$;

CREATE OR REPLACE FUNCTION app_internal.update_anniversary_original_date(
  p_session_hash text,p_command uuid,p_anniversary uuid,p_version bigint,p_original_date date
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  owner uuid;
  bound_grant uuid;
  space_key uuid;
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
  -- Match the shared write and revoke lock order before inspecting any receipt.
  SELECT owner_id INTO owner FROM couple_calendar.anniversaries WHERE id=p_anniversary;
  IF NOT FOUND THEN RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501'; END IF;
  IF owner=actor THEN
    PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501'; END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id=actor AND token_hash=p_session_hash
      AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
    IF NOT FOUND OR app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor THEN
      RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501';
    END IF;
  ELSE
    SELECT g.id,g.space_id INTO bound_grant,space_key FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
      WHERE g.resource_id=p_anniversary AND g.grantee_id=actor AND g.revoked_at IS NULL AND g.role='editor';
    IF NOT FOUND OR app_internal.lock_active_space_write(p_session_hash,space_key) IS DISTINCT FROM actor THEN
      RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501';
    END IF;
  END IF;
  PERFORM 1 FROM account_platform.resources WHERE id=p_anniversary AND owner_id=owner
    AND module='M05' AND kind='anniversary' AND deleted_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501'; END IF;
  IF bound_grant IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resource_grants WHERE id=bound_grant AND space_id=space_key
      AND resource_id=p_anniversary AND grantee_id=actor AND revoked_at IS NULL AND role='editor' FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501'; END IF;
  END IF;
  SELECT version INTO current_version FROM couple_calendar.anniversaries WHERE id=p_anniversary FOR UPDATE;
  IF NOT FOUND OR app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor
    OR NOT app_internal.can_read_resource(p_session_hash,p_anniversary)
    OR NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id=actor
      AND token_hash=p_session_hash AND expires_at>clock_timestamp() AND revoked_at IS NULL) THEN
    RAISE EXCEPTION 'anniversary denied' USING ERRCODE='42501';
  END IF;
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'anniversary.update_original_date' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'anniversary command conflict' USING ERRCODE='22023';
    END IF;
    RETURN p_version+1;
  END IF;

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
