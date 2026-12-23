-- Keep the series timezone and number of nights. A clock edit never rekeys a day.
-- Select the same side of a DST fold as projectTime. PostgreSQL shifts gaps by
-- the size of the transition. A series configured to skip gaps returns NULL.
CREATE FUNCTION app_internal.calendar_wall_instant(
  wall timestamp,zone text,rule jsonb,preferred integer
) RETURNS timestamptz LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $fn$
  WITH candidates AS (
    SELECT DISTINCT ((wall AT TIME ZONE 'UTC') - ((probe AT TIME ZONE zone) - (probe AT TIME ZONE 'UTC'))) AS instant
    FROM (VALUES ((wall AT TIME ZONE zone)-interval '24 hours'),(wall AT TIME ZONE zone),
                 ((wall AT TIME ZONE zone)+interval '24 hours')) AS probes(probe)
  )
  SELECT coalesce(
    (SELECT instant FROM candidates WHERE instant AT TIME ZONE zone=wall
      ORDER BY (extract(epoch FROM wall-(instant AT TIME ZONE 'UTC'))/60=preferred) DESC NULLS LAST,
        CASE WHEN rule->>'dstFoldPolicy'='later' THEN instant END DESC,instant ASC LIMIT 1),
    CASE WHEN rule->>'dstGapPolicy'='shift_forward'
      AND ((wall AT TIME ZONE zone) AT TIME ZONE zone)-wall BETWEEN interval '0' AND interval '3 hours'
      THEN wall AT TIME ZONE zone END)
$fn$;
REVOKE ALL ON FUNCTION app_internal.calendar_wall_instant(timestamp,text,jsonb,integer) FROM PUBLIC;

-- Retain the existing edit receipt, audit, series lock and history machinery.
DO $extend$
DECLARE
  original text:=pg_get_functiondef('app_internal.set_calendar_event_occurrence_edit(text,uuid,uuid,date,text,jsonb)'::regprocedure);
  revised text;
BEGIN
  revised:=replace(original,$old$key NOT IN ('title','category','description','status')$old$,
                             $new$key NOT IN ('title','category','description','status','timing')$new$);
  IF revised=original THEN RAISE EXCEPTION 'Missing occurrence edit validation'; END IF;
  EXECUTE revised;

  -- Lock rows in the same order on delivery and reschedule, even on ties.
  original:=pg_get_functiondef('app_internal.process_due_calendar_reminders(text)'::regprocedure);
  revised:=replace(original,'ORDER BY c.starts_at,c.offset_minutes DESC FOR UPDATE OF c',
                            'ORDER BY c.starts_at,c.offset_minutes DESC,c.id FOR UPDATE OF c');
  IF revised=original THEN RAISE EXCEPTION 'Missing calendar reminder lock'; END IF;
  EXECUTE revised;
END
$extend$;

ALTER FUNCTION app_internal.apply_calendar_occurrence_change(text,uuid,uuid,date,text,jsonb,jsonb,date,boolean)
  RENAME TO record_calendar_occurrence_change;
DO $guard$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.record_calendar_occurrence_change(text,uuid,uuid,date,text,jsonb,jsonb,date,boolean)
      FROM ourspace_runtime;
  END IF;
END
$guard$;

CREATE FUNCTION app_internal.apply_calendar_occurrence_change(
  p_hash text,p_command uuid,p_event uuid,p_day date,p_scope text,p_expected jsonb,
  p_changes jsonb,p_move date,p_cancel boolean
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  e couple_calendar.events%ROWTYPE;
  rule jsonb;
  clocks jsonb:=p_changes->'timing';
  pending uuid[];
  target record;
  day_key date;
  start_wall timestamp;
  end_wall timestamp;
  first_instant timestamptz;
  last_instant timestamptz;
  keep_first boolean;
BEGIN
  IF clocks IS NULL AND p_move IS NULL THEN
    RETURN app_internal.record_calendar_occurrence_change(p_hash,p_command,p_event,p_day,p_scope,p_expected,p_changes,p_move,p_cancel);
  END IF;
  IF actor IS NULL OR NOT app_internal.can_manage_calendar_event(p_hash,p_event) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  PERFORM app_internal.lock_calendar_write(p_hash,p_event);
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  SELECT recurrence_rule INTO rule FROM couple_calendar.event_series WHERE event_id=p_event FOR UPDATE;
  IF EXISTS (SELECT FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command) THEN
    RETURN app_internal.record_calendar_occurrence_change(p_hash,p_command,p_event,p_day,p_scope,p_expected,p_changes,p_move,p_cancel);
  END IF;
  IF clocks IS NOT NULL AND (e.is_all_day OR jsonb_typeof(clocks)<>'object'
      OR NOT (clocks ?& ARRAY['start','end']) OR clocks-'start'-'end'<>'{}'::jsonb
      OR coalesce(clocks->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
      OR (e.end_local IS NULL) IS DISTINCT FROM (clocks->'end'='null'::jsonb)
      OR (e.end_local IS NOT NULL AND coalesce(clocks->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$')) THEN
    RAISE EXCEPTION 'invalid occurrence clock' USING ERRCODE='22023';
  END IF;

  -- Snapshot only enabled pending rows before the existing invalidation triggers.
  -- A processed, revoked, disabled or skipped configuration must never restart.
  SELECT array_agg(id) INTO pending FROM (
    SELECT id FROM couple_calendar.event_reminder_configs
    WHERE event_id=p_event AND enabled AND state IN ('scheduled','deferred')
      AND (p_scope='entire_series' OR occurrence_date=p_day OR (p_scope='this_and_following' AND occurrence_date>p_day))
    ORDER BY starts_at,offset_minutes DESC,id FOR UPDATE
  ) locked;
  PERFORM app_internal.record_calendar_occurrence_change(p_hash,p_command,p_event,p_day,p_scope,p_expected,p_changes,p_move,p_cancel);

  IF e.is_all_day THEN
    WITH zones AS (
      SELECT c.id,coalesce(pref.timezone,'Asia/Ho_Chi_Minh') AS zone
      FROM couple_calendar.event_reminder_configs c
      LEFT JOIN account_platform.personal_preferences pref ON pref.user_id=c.recipient_id
      WHERE c.id=ANY(pending)
    )
    UPDATE couple_calendar.event_reminder_configs c SET
      starts_at=p_move::timestamp AT TIME ZONE z.zone,
      ends_at=(p_move+coalesce(e.end_date-e.start_date,0)+1)::timestamp AT TIME ZONE z.zone,
      enabled=true,state='scheduled'
    FROM zones z WHERE z.id=c.id AND p_move::timestamp AT TIME ZONE z.zone>now();
    RETURN true;
  END IF;
  IF p_move IS NOT NULL THEN
    SELECT d.changes->'timing' INTO clocks FROM couple_calendar.event_occurrence_edits d
    WHERE d.series_event_id=p_event AND d.changes ? 'timing'
      AND (d.scope='entire_series' OR d.original_date=p_day OR (d.scope='this_and_following' AND d.original_date<p_day))
    ORDER BY d.created_at DESC,d.command_id DESC LIMIT 1;
  END IF;
  FOR target IN
    SELECT p_day AS original_date
    UNION
    SELECT c.occurrence_date FROM couple_calendar.event_reminder_configs c WHERE c.id=ANY(pending)
  LOOP
    SELECT coalesce(x.override_start_date,target.original_date) INTO day_key
    FROM couple_calendar.event_occurrence_exceptions x
    WHERE x.series_event_id=p_event AND x.original_date=target.original_date;
    day_key:=coalesce(day_key,target.original_date);
    keep_first:=target.original_date=e.start_date AND day_key=e.start_date;
    start_wall:=day_key+coalesce((clocks->>'start')::time,e.start_local::time);
    end_wall:=(day_key+(e.end_local::date-e.start_date))+coalesce((clocks->>'end')::time,e.end_local::time);
    first_instant:=app_internal.calendar_wall_instant(start_wall,e.time_zone,rule,
      CASE WHEN keep_first AND start_wall=e.start_local THEN e.start_offset_minutes END);
    end_wall:=end_wall+((first_instant AT TIME ZONE e.time_zone)-start_wall);
    last_instant:=app_internal.calendar_wall_instant(end_wall,e.time_zone,rule,
      CASE WHEN keep_first AND end_wall=e.end_local THEN e.end_offset_minutes END);
    IF first_instant IS NULL OR (e.end_local IS NOT NULL AND (last_instant IS NULL OR last_instant<=first_instant)) THEN
      IF target.original_date=p_day THEN
        RAISE EXCEPTION 'invalid selected occurrence clock' USING ERRCODE='22023';
      END IF;
      CONTINUE;
    END IF;
    UPDATE couple_calendar.event_reminder_configs SET starts_at=first_instant,ends_at=last_instant,
      enabled=true,state='scheduled'
    WHERE id=ANY(pending) AND occurrence_date=target.original_date AND first_instant>now() AND last_instant IS NOT NULL;
  END LOOP;
  RETURN true;
END
$fn$;
REVOKE ALL ON FUNCTION app_internal.apply_calendar_occurrence_change(text,uuid,uuid,date,text,jsonb,jsonb,date,boolean) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.apply_calendar_occurrence_change(text,uuid,uuid,date,text,jsonb,jsonb,date,boolean) TO ourspace_runtime;
  END IF;
END
$grant$;
