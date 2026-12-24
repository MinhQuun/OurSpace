CREATE OR REPLACE FUNCTION app_internal.cancel_calendar_event(
  p_hash text,p_command uuid,p_event uuid,p_expected_version bigint,p_scope text,p_confirmed boolean
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid:=app_internal.session_actor(p_hash); e couple_calendar.events%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_expected_version IS NULL OR p_expected_version<1
    OR p_scope IS DISTINCT FROM 'event' OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid calendar cancellation' USING ERRCODE='22023';
  END IF;
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,p_event) OR NOT (
    e.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_event AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL)
  ) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_event,p_expected_version,p_scope,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.cancel' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar command conflict' USING ERRCODE='40001';
    END IF;
    RETURN e.version;
  END IF;
  IF e.version<>p_expected_version OR e.status IN ('cancelled','completed') THEN
    RAISE EXCEPTION 'calendar version conflict' USING ERRCODE='40001';
  END IF;
  IF EXISTS(SELECT FROM couple_calendar.event_series WHERE event_id=p_event) THEN
    RAISE EXCEPTION 'explicit recurrence scope required' USING ERRCODE='22023';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.cancel',fingerprint,p_event);
  PERFORM set_config('app.calendar_actor_id',actor::text,true);
  UPDATE couple_calendar.events SET status='cancelled',version=version+1,updated_at=clock_timestamp()
    WHERE id=p_event RETURNING version INTO e.version;
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.cancel',p_event);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_event,e.version,'calendar.event.cancelled');
  RETURN e.version;
END;
$fn$;
CREATE OR REPLACE FUNCTION app_internal.set_calendar_event_occurrence_scope(
  p_session_hash text,p_command uuid,p_series_event_id uuid,p_original_date date,
  p_scope text,p_override_start_date date,p_is_cancelled boolean
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  series_row couple_calendar.event_series%ROWTYPE;
  event_start_date date;
  event_status text;
  event_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_series_event_id IS NULL OR p_original_date IS NULL
    OR p_scope IS NULL OR p_scope NOT IN ('this_occurrence','this_and_following','entire_series')
    OR p_is_cancelled IS NULL OR (p_is_cancelled AND p_override_start_date IS NOT NULL)
    OR (NOT p_is_cancelled AND (p_scope<>'this_occurrence' OR p_override_start_date IS NULL)) THEN
    RAISE EXCEPTION 'invalid recurrence scope' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  SELECT start_date,status INTO event_start_date,event_status
    FROM couple_calendar.events WHERE id=p_series_event_id FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash,p_series_event_id) OR NOT EXISTS (
    SELECT 1 FROM account_platform.resources resource
    WHERE resource.id=p_series_event_id AND resource.deleted_at IS NULL
      AND (resource.owner_id=actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants grant_row
        JOIN account_platform.couple_spaces space_row ON space_row.id=grant_row.space_id
        WHERE grant_row.resource_id=resource.id AND grant_row.grantee_id=actor
          AND grant_row.role='editor' AND grant_row.revoked_at IS NULL AND space_row.state='active'
      ))
  ) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  SELECT * INTO series_row FROM couple_calendar.event_series WHERE event_id=p_series_event_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'calendar series unavailable' USING ERRCODE='42501'; END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_series_event_id,p_original_date,p_scope,p_override_start_date,p_is_cancelled)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.occurrence_scope' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar occurrence scope command conflict' USING ERRCODE='22023';
    END IF;
    RETURN true;
  END IF;
  -- Check replay first. A confirmed truncation removes the date from the rule.
  IF event_status IN ('cancelled','completed') THEN
    RAISE EXCEPTION 'inactive calendar series' USING ERRCODE='40001';
  END IF;
  IF p_original_date<event_start_date OR p_original_date>(series_row.recurrence_rule->>'endDate')::date THEN
    RAISE EXCEPTION 'occurrence outside series' USING ERRCODE='22023';
  END IF;
  IF p_scope='this_occurrence' THEN
    INSERT INTO couple_calendar.event_occurrence_exceptions(series_event_id,original_date,override_start_date,is_cancelled,created_by)
      VALUES(p_series_event_id,p_original_date,p_override_start_date,p_is_cancelled,actor)
      ON CONFLICT(series_event_id,original_date) DO UPDATE SET
        override_start_date=excluded.override_start_date,is_cancelled=excluded.is_cancelled,
        updated_at=clock_timestamp(),version=couple_calendar.event_occurrence_exceptions.version+1;
    UPDATE couple_calendar.event_series SET updated_at=clock_timestamp(),version=version+1 WHERE event_id=p_series_event_id;
    SELECT version INTO event_revision FROM couple_calendar.event_series WHERE event_id=p_series_event_id;
  ELSIF p_scope='this_and_following' THEN
    IF NOT p_is_cancelled OR p_original_date<=event_start_date THEN
      RAISE EXCEPTION 'invalid recurrence truncation date' USING ERRCODE='22023';
    END IF;
    UPDATE couple_calendar.event_series
      SET recurrence_rule=(recurrence_rule-'count')||jsonb_build_object('endDate',to_char(p_original_date-1,'YYYY-MM-DD')),
          updated_at=clock_timestamp(),version=version+1
      WHERE event_id=p_series_event_id;
    SELECT version INTO event_revision FROM couple_calendar.event_series WHERE event_id=p_series_event_id;
  ELSE
    PERFORM set_config('app.calendar_actor_id',actor::text,true);
    UPDATE couple_calendar.events SET status='cancelled',updated_at=clock_timestamp(),version=version+1
      WHERE id=p_series_event_id;
    -- All scopes share one outbox key space, independent of the Event version.
    UPDATE couple_calendar.event_series SET updated_at=clock_timestamp(),version=version+1
      WHERE event_id=p_series_event_id RETURNING version INTO event_revision;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.occurrence_scope',fingerprint,p_series_event_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.occurrence_scope',p_series_event_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_series_event_id,event_revision,'calendar.event.occurrence_scope');
  RETURN true;
END;
$function$;
