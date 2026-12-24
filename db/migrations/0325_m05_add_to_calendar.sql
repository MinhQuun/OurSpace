-- M05 D19. An unsuccessful link must roll back the private Event as well.
CREATE FUNCTION app_internal.add_calendar_source_event(
  p_hash text,p_command uuid,p_source uuid,p_source_version bigint,
  p_title text,p_category text,p_description text,p_status text,p_schedule jsonb,p_location text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  target uuid;
  binding uuid;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501'; END IF;
  IF p_command IS NULL OR p_source IS NULL OR coalesce(p_source_version,0)<1
    OR coalesce(p_status,'') NOT IN ('tentative','confirmed')
    OR app_internal.valid_calendar_schedule(p_schedule) IS NOT TRUE THEN
    RAISE EXCEPTION 'invalid source event' USING ERRCODE='22023';
  END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_source,p_source_version,
    p_title,p_category,p_description,p_status,p_schedule,p_location)::text,'UTF8')),'hex');
  -- Serialize retries separately. Legacy linking locks the resource before the
  -- generic command lock. The receipts primary key fences cross-operation reuse.
  PERFORM pg_advisory_xact_lock(hashtextextended('calendar.source.add:'||actor::text||':'||p_command::text,0));
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.source.add' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'source command conflict' USING ERRCODE='40001';
    END IF;
    binding:=prior.result_ref;
    SELECT l.event_id INTO target FROM couple_calendar.event_source_links l
      WHERE l.id=binding AND l.source_resource_id=p_source;
    IF NOT FOUND THEN RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501'; END IF;
  END IF;

  PERFORM app_internal.lock_calendar_write(p_hash,target,p_source);
  PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE account_id=actor AND token_hash=p_hash
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501'; END IF;
  IF target IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources WHERE id=target FOR SHARE;
  END IF;
  PERFORM 1 FROM account_platform.resources WHERE id=p_source AND deleted_at IS NULL
    AND ((module='M03' AND kind='date_plan') OR (module='M04' AND kind='activity')) FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,p_source) THEN
    RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (SELECT FROM account_platform.resources WHERE id=p_source AND owner_id=actor) THEN
    PERFORM 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
      WHERE g.resource_id=p_source AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL FOR SHARE OF g;
    IF NOT FOUND THEN RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501'; END IF;
  END IF;
  IF binding IS NULL THEN
    IF NOT EXISTS (SELECT FROM account_platform.resources WHERE id=p_source AND version=p_source_version) THEN
      RAISE EXCEPTION 'source version conflict' USING ERRCODE='40001';
    END IF;
    -- Each internal operation records its normal audit and outbox entries.
    target:=app_internal.register_calendar_event_with_recurrence(
      p_hash,gen_random_uuid(),p_title,p_category,p_description,p_status,
      (p_schedule->>0)::boolean,(p_schedule->>1)::date,(p_schedule->>2)::date,p_schedule->>3,
      (p_schedule->>4)::timestamp,(p_schedule->>5)::timestamptz,(p_schedule->>6)::smallint,
      (p_schedule->>7)::timestamp,(p_schedule->>8)::timestamptz,(p_schedule->>9)::smallint,
      NULL,p_location);
    binding:=app_internal.link_calendar_source(p_hash,gen_random_uuid(),target,p_source,
      'calendar','event',NULL,1,p_source_version);
    INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
      VALUES(actor,p_command,'M05','calendar.source.add',fingerprint,binding);
  END IF;
  -- A receipt does not confer access or recreate a removed link.
  IF NOT app_internal.can_propose_calendar_source(p_hash,target,binding)
    OR NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id=actor AND token_hash=p_hash
      AND revoked_at IS NULL AND expires_at>clock_timestamp()) THEN
    RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501';
  END IF;
  RETURN target;
END
$fn$;

REVOKE ALL ON FUNCTION app_internal.add_calendar_source_event(text,uuid,uuid,bigint,text,text,text,text,jsonb,text) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.add_calendar_source_event(text,uuid,uuid,bigint,text,text,text,text,jsonb,text) TO ourspace_runtime;
  END IF;
END
$runtime$;
