-- M05: owner/editor Event edits are version-fenced and preserve reminder identity.
CREATE FUNCTION app_internal.edit_calendar_event(
  p_hash text,p_command uuid,p_event uuid,p_expected_version bigint,
  p_title text,p_category text,p_description text,p_is_all_day boolean,
  p_start_date date,p_end_date date,p_time_zone text,
  p_start_local timestamp without time zone,p_start_at timestamptz,p_start_offset_minutes smallint,
  p_end_local timestamp without time zone,p_end_at timestamptz,p_end_offset_minutes smallint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  e couple_calendar.events%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  reminder_ids uuid[];
  next_version bigint;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_expected_version<1
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 160
    OR p_category NOT IN ('couple_date','anniversary','birthday','trip','personal','appointment','custom')
    OR p_is_all_day IS NULL OR p_start_date IS NULL
    OR (p_description IS NOT NULL AND length(p_description)>4000) THEN
    RAISE EXCEPTION 'invalid calendar edit' USING ERRCODE='22023';
  END IF;
  IF p_is_all_day THEN
    IF (p_end_date IS NOT NULL AND p_end_date<p_start_date) OR p_time_zone IS NOT NULL
      OR p_start_local IS NOT NULL OR p_start_at IS NOT NULL OR p_start_offset_minutes IS NOT NULL
      OR p_end_local IS NOT NULL OR p_end_at IS NOT NULL OR p_end_offset_minutes IS NOT NULL THEN
      RAISE EXCEPTION 'invalid all-day timing' USING ERRCODE='22023';
    END IF;
  ELSIF p_end_date IS NOT NULL OR p_time_zone IS NULL
      OR NOT EXISTS (SELECT FROM pg_timezone_names WHERE name=p_time_zone)
      OR p_start_local IS NULL OR p_start_at IS NULL OR p_start_offset_minutes NOT BETWEEN -840 AND 840
      OR (p_end_local IS NULL)<>(p_end_at IS NULL)
      OR (p_end_local IS NULL)<>(p_end_offset_minutes IS NULL)
      OR p_start_date<>p_start_local::date
      OR p_start_at<>(p_start_local AT TIME ZONE 'UTC')-make_interval(mins=>p_start_offset_minutes)
      OR (p_end_local IS NOT NULL AND (p_end_offset_minutes NOT BETWEEN -840 AND 840
        OR p_end_at<>(p_end_local AT TIME ZONE 'UTC')-make_interval(mins=>p_end_offset_minutes)))
      OR (p_end_at IS NOT NULL AND p_end_at<=p_start_at) THEN
    RAISE EXCEPTION 'invalid timed event' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_event,p_expected_version,btrim(p_title),p_category,p_description,p_is_all_day,p_start_date,p_end_date,
    p_time_zone,p_start_local,p_start_at,p_start_offset_minutes,p_end_local,p_end_at,p_end_offset_minutes
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.edit' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar edit command conflict' USING ERRCODE='40001';
    END IF;
    RETURN p_expected_version+1;
  END IF;

  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,p_event) OR NOT (
    e.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_event AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL)
  ) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  IF e.version<>p_expected_version THEN
    RAISE EXCEPTION 'calendar version conflict' USING ERRCODE='40001';
  END IF;
  IF e.status IN ('cancelled','completed') OR EXISTS (
    SELECT FROM couple_calendar.event_series s WHERE s.event_id=p_event
  ) THEN
    RAISE EXCEPTION 'calendar edit scope unavailable' USING ERRCODE='22023';
  END IF;

  SELECT coalesce(array_agg(c.id),'{}'::uuid[]) INTO reminder_ids
  FROM couple_calendar.event_reminder_configs c
  WHERE c.event_id=p_event AND c.enabled AND c.processed_at IS NULL;

  PERFORM set_config('app.calendar_actor_id',actor::text,true);
  UPDATE couple_calendar.events SET
    title=btrim(p_title),category=p_category,description=p_description,
    is_all_day=p_is_all_day,start_date=p_start_date,end_date=p_end_date,time_zone=p_time_zone,
    start_local=p_start_local,start_at=p_start_at,start_offset_minutes=p_start_offset_minutes,
    end_local=p_end_local,end_at=p_end_at,end_offset_minutes=p_end_offset_minutes,
    version=version+1,updated_at=clock_timestamp()
  WHERE id=p_event RETURNING version INTO next_version;

  UPDATE couple_calendar.event_reminder_configs c SET
    occurrence_date=p_start_date,
    starts_at=CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN c.starts_at
      WHEN p_is_all_day THEN p_start_date::timestamp AT TIME ZONE coalesce(pref.timezone,'Asia/Ho_Chi_Minh') ELSE p_start_at END,
    ends_at=CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN c.ends_at
      WHEN p_is_all_day THEN (coalesce(p_end_date,p_start_date)+1)::timestamp AT TIME ZONE coalesce(pref.timezone,'Asia/Ho_Chi_Minh') ELSE p_end_at END,
    enabled=CASE WHEN p_is_all_day
      THEN (coalesce(p_end_date,p_start_date)+1)::timestamp AT TIME ZONE coalesce(pref.timezone,'Asia/Ho_Chi_Minh')>clock_timestamp()
      ELSE p_end_at IS NOT NULL AND p_end_at>clock_timestamp() END,
    state=CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN 'cancelled'
      WHEN (CASE WHEN p_is_all_day THEN (coalesce(p_end_date,p_start_date)+1)::timestamp AT TIME ZONE coalesce(pref.timezone,'Asia/Ho_Chi_Minh') ELSE p_end_at END)>clock_timestamp() THEN 'scheduled' ELSE 'skipped' END
  FROM unnest(reminder_ids) reminder(id)
  LEFT JOIN account_platform.personal_preferences pref ON pref.user_id=c.recipient_id
  WHERE c.id=reminder.id AND c.processed_at IS NULL;

  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.edit',fingerprint,p_event);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.edit',p_event);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_event,next_version,'calendar.event.edited');
  RETURN next_version;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.edit_calendar_event(
  text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,
  timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint
) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.edit_calendar_event(
      text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,
      timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint
    ) TO ourspace_runtime;
  END IF;
END
$runtime$;
