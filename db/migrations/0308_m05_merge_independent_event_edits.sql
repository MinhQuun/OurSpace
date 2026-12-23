-- M05 AC-66..68. Preserve the 0303 edit signature, grants and receipt fingerprint.
CREATE OR REPLACE FUNCTION app_internal.edit_calendar_event(
  p_hash text,p_command uuid,p_event uuid,p_expected_version bigint,
  p_title text,p_category text,p_description text,p_is_all_day boolean,
  p_start_date date,p_end_date date,p_time_zone text,
  p_start_local timestamp without time zone,p_start_at timestamptz,p_start_offset_minutes smallint,
  p_end_local timestamp without time zone,p_end_at timestamptz,p_end_offset_minutes smallint,
  p_details jsonb
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  e couple_calendar.events%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  reminder_ids uuid[];
  next_version bigint;
  base jsonb;
  original jsonb;
  incoming jsonb;
  current_values jsonb;
  field text;
BEGIN
  IF p_details IS NULL OR jsonb_typeof(p_details)<>'object'
    OR (p_details-'location'-'status')<>'{}'::jsonb
    OR (p_details ? 'status' AND coalesce(p_details->>'status','') NOT IN ('tentative','confirmed','completed'))
    OR (p_details ? 'location' AND jsonb_typeof(p_details->'location') NOT IN ('null','string'))
    OR length(p_details->>'location')>300 OR p_category IS NULL OR p_expected_version IS NULL
    OR actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_expected_version<1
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
    p_details,p_event,p_expected_version,btrim(p_title),p_category,p_description,p_is_all_day,p_start_date,p_end_date,
    p_time_zone,p_start_local,p_start_at,p_start_offset_minutes,p_end_local,p_end_at,p_end_offset_minutes
  )::text,'UTF8')),'hex');
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,p_event) OR NOT (
    e.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_event AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL)
  ) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  IF p_details->>'status'='completed' AND e.owner_id<>actor THEN
    RAISE EXCEPTION 'owner confirmation required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.edit' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar edit command conflict' USING ERRCODE='40001';
    END IF;
    -- A merged edit may commit several versions beyond the form's base.
    SELECT source_revision INTO STRICT next_version FROM app_internal.outbox
      WHERE actor_id=actor AND command_id=p_command AND source_module='M05'
        AND source_id=p_event AND event_type='calendar.event.edited';
    RETURN next_version;
  END IF;

  IF e.version<>p_expected_version THEN
    -- Compare the submitted form with its immutable base under the Event row lock.
    -- Never rebase across Trash/restore, a terminal status or incomplete history.
    SELECT snapshot INTO base FROM couple_calendar.event_revisions
      WHERE event_id=p_event AND revision=p_expected_version;
    -- The original Trash and restore snapshots omit location. Neither transition
    -- modifies it. Resolve it at the draft revision, never from a later edit.
    IF base IS NOT NULL AND NOT (base ? 'location') THEN
      base:=base||jsonb_build_object('location',(
        SELECT snapshot->'location' FROM couple_calendar.event_revisions
        WHERE event_id=p_event AND revision<p_expected_version AND snapshot ? 'location'
        ORDER BY revision DESC LIMIT 1
      ));
    END IF;
    IF p_expected_version>e.version OR base IS NULL
      OR p_details->>'status'='completed' OR e.status IN ('cancelled','completed')
      OR EXISTS (SELECT FROM couple_calendar.event_revisions
        WHERE event_id=p_event AND revision>p_expected_version AND action<>'updated') THEN
      RAISE EXCEPTION 'calendar version conflict' USING ERRCODE='40001';
    END IF;

    -- Date, wall time, zone and instant form a single value, including DST folds.
    original:=jsonb_build_object('title',base->'title','category',base->'category',
      'description',base->'description','location',base->'location','status',base->'status',
      'timing',jsonb_build_array(base->'isAllDay',base->'startDate',base->'endDate',base->'timeZone',
        (base->>'startLocal')::timestamp,(base->>'startAt')::timestamptz,
        (base->>'endLocal')::timestamp,(base->>'endAt')::timestamptz));
    incoming:=jsonb_build_object('title',btrim(p_title),'category',p_category,
      'description',p_description,'location',CASE WHEN p_details ? 'location'
        THEN nullif(btrim(p_details->>'location'),'') ELSE base->>'location' END,
      'status',coalesce(p_details->>'status',base->>'status'),
      'timing',jsonb_build_array(p_is_all_day,p_start_date,p_end_date,p_time_zone,
        p_start_local,p_start_at,p_end_local,p_end_at));
    current_values:=jsonb_build_object('title',e.title,'category',e.category,
      'description',e.description,'location',e.location,'status',e.status,
      'timing',jsonb_build_array(e.is_all_day,e.start_date,e.end_date,e.time_zone,
        e.start_local,e.start_at,e.end_local,e.end_at));

    FOR field IN SELECT jsonb_object_keys(original) LOOP
      IF incoming->field = original->field THEN
        incoming:=jsonb_set(incoming,ARRAY[field],current_values->field);
      ELSIF current_values->field <> original->field THEN
        RAISE EXCEPTION 'calendar version conflict' USING ERRCODE='40001';
      END IF;
    END LOOP;
    p_title:=incoming->>'title';
    p_category:=incoming->>'category';
    p_description:=incoming->>'description';
    p_details:=jsonb_build_object('location',incoming->'location','status',incoming->'status');
    IF original->'timing' <> current_values->'timing' THEN
      p_is_all_day:=e.is_all_day;
      p_start_date:=e.start_date;
      p_end_date:=e.end_date;
      p_time_zone:=e.time_zone;
      p_start_local:=e.start_local;
      p_start_at:=e.start_at;
      p_start_offset_minutes:=e.start_offset_minutes;
      p_end_local:=e.end_local;
      p_end_at:=e.end_at;
      p_end_offset_minutes:=e.end_offset_minutes;
    END IF;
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
    location=CASE WHEN p_details ? 'location' THEN nullif(btrim(p_details->>'location'),'') ELSE e.location END,
    status=coalesce(p_details->>'status',e.status),
    is_all_day=p_is_all_day,start_date=p_start_date,end_date=p_end_date,time_zone=p_time_zone,
    start_local=p_start_local,start_at=p_start_at,start_offset_minutes=p_start_offset_minutes,
    end_local=p_end_local,end_at=p_end_at,end_offset_minutes=p_end_offset_minutes,
    version=version+1,updated_at=clock_timestamp()
  WHERE id=p_event RETURNING version INTO next_version;

  UPDATE couple_calendar.event_reminder_configs c SET
    occurrence_date=p_start_date,
    starts_at=CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN c.starts_at
      WHEN p_is_all_day THEN p_start_date::timestamp AT TIME ZONE app_internal.calendar_edit_recipient_timezone(c.recipient_id) ELSE p_start_at END,
    ends_at=CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN c.ends_at
      WHEN p_is_all_day THEN (coalesce(p_end_date,p_start_date)+1)::timestamp AT TIME ZONE app_internal.calendar_edit_recipient_timezone(c.recipient_id) ELSE p_end_at END,
    enabled=CASE WHEN p_is_all_day
      THEN (coalesce(p_end_date,p_start_date)+1)::timestamp AT TIME ZONE app_internal.calendar_edit_recipient_timezone(c.recipient_id)>clock_timestamp()
      ELSE p_end_at IS NOT NULL AND p_end_at>clock_timestamp() END,
    state=CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN 'cancelled'
      WHEN (CASE WHEN p_is_all_day THEN (coalesce(p_end_date,p_start_date)+1)::timestamp AT TIME ZONE app_internal.calendar_edit_recipient_timezone(c.recipient_id) ELSE p_end_at END)>clock_timestamp() THEN 'scheduled' ELSE 'skipped' END
  FROM unnest(reminder_ids) reminder(id)
  WHERE c.id=reminder.id AND c.processed_at IS NULL AND (p_details->>'status') IS DISTINCT FROM 'completed';

  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.edit',fingerprint,p_event);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.edit',p_event);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_event,next_version,'calendar.event.edited');
  RETURN next_version;
END;
$fn$;
