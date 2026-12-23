-- CC-10. A change of cadence starts a new segment without changing the
-- event identity, invitation, earlier segments or original exception keys.
CREATE FUNCTION app_internal.calendar_rule_segments(p_hash text,p_event uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  WITH revisions AS (
    SELECT CASE WHEN d.scope='entire_series' THEN e.start_date ELSE d.original_date END AS anchor,
      d.changes->'pattern' AS rule,d.created_at,d.command_id
    FROM couple_calendar.event_occurrence_edits d
    JOIN couple_calendar.events e ON e.id=d.series_event_id
    WHERE d.series_event_id=p_event AND d.changes ? 'pattern'
      AND app_internal.can_read_resource(p_hash,p_event)
  ), ordered AS (
    SELECT *,min(anchor) OVER (ORDER BY created_at DESC,command_id DESC
        ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS next_cut
    FROM revisions
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object('from',anchor,'rule',rule) ORDER BY anchor)
    FILTER (WHERE next_cut IS NULL OR anchor<next_cut),'[]'::jsonb) FROM ordered
$fn$;

-- A pattern is an interval anchored on its first day. Month/year arithmetic
-- always uses the anchor (Jan 31 -> Feb 28 -> Mar 31).
CREATE FUNCTION app_internal.calendar_pattern_matches(anchor date,pattern jsonb,day_key date)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $fn$
  WITH distance AS (
    SELECT (extract(year FROM day_key)-extract(year FROM anchor))::integer AS years,
           (extract(month FROM day_key)-extract(month FROM anchor))::integer AS months
  ), periods AS (
    SELECT CASE pattern->>'frequency'
      WHEN 'daily' THEN day_key-anchor
      WHEN 'weekly' THEN (day_key-anchor)/7
      WHEN 'monthly' THEN years*12+months
      WHEN 'yearly' THEN years END AS period
    FROM distance
  )
  SELECT day_key>=anchor AND day_key<=coalesce((pattern->>'endDate')::date,'infinity'::date)
    AND period%(pattern->>'interval')::integer=0
    AND (NOT pattern ? 'count' OR period/(pattern->>'interval')::integer<(pattern->>'count')::integer)
    AND day_key=CASE pattern->>'frequency'
      WHEN 'daily' THEN anchor+period
      WHEN 'weekly' THEN anchor+period*7
      WHEN 'monthly' THEN (anchor+make_interval(months=>period))::date
      WHEN 'yearly' THEN (anchor+make_interval(years=>period))::date END
  FROM periods
$fn$;

-- Recheck the winning segment under the writer's series lock. Receipt
-- verification stays ahead of this check so an old command can still replay.
CREATE FUNCTION app_internal.calendar_matches_segment(p_event uuid,p_day date)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT coalesce((
    SELECT app_internal.calendar_pattern_matches(
      CASE WHEN d.scope='entire_series' THEN e.start_date ELSE d.original_date END,
      d.changes->'pattern',p_day)
    FROM couple_calendar.event_occurrence_edits d
    JOIN couple_calendar.events e ON e.id=d.series_event_id
    WHERE d.series_event_id=p_event AND d.changes ? 'pattern'
      AND (d.scope='entire_series' OR d.original_date<=p_day)
    ORDER BY d.created_at DESC,d.command_id DESC LIMIT 1
  ),true)
$fn$;
REVOKE ALL ON FUNCTION app_internal.calendar_matches_segment(uuid,date) FROM PUBLIC;

-- A real day must survive both exceptions and the wall-clock projection.
CREATE FUNCTION app_internal.calendar_pattern_slot_available(p_event uuid,p_day date)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  e couple_calendar.events%ROWTYPE;
  rule jsonb;
  day_key date;
  clocks jsonb;
  start_wall timestamp;
  end_wall timestamp;
  first_instant timestamptz;
  last_instant timestamptz;
BEGIN
  SELECT CASE WHEN x.is_cancelled THEN NULL ELSE x.override_start_date END INTO day_key
    FROM couple_calendar.event_occurrence_exceptions x
    WHERE x.series_event_id=p_event AND x.original_date=p_day;
  IF NOT FOUND THEN day_key:=p_day; END IF;
  IF day_key IS NULL THEN RETURN false; END IF;
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event;
  IF e.is_all_day THEN RETURN true; END IF;
  SELECT recurrence_rule INTO rule FROM couple_calendar.event_series WHERE event_id=p_event;
  SELECT d.changes->'timing' INTO clocks FROM couple_calendar.event_occurrence_edits d
    WHERE d.series_event_id=p_event AND d.changes ? 'timing'
      AND (d.scope='entire_series' OR d.original_date=p_day OR (d.scope='this_and_following' AND d.original_date<p_day))
    ORDER BY d.created_at DESC,d.command_id DESC LIMIT 1;
  start_wall:=day_key+coalesce((clocks->>'start')::time,e.start_local::time);
  end_wall:=(day_key+(e.end_local::date-e.start_date))+coalesce((clocks->>'end')::time,e.end_local::time);
  first_instant:=app_internal.calendar_wall_instant(start_wall,e.time_zone,rule,
    CASE WHEN p_day=e.start_date AND start_wall=e.start_local THEN e.start_offset_minutes END);
  IF first_instant IS NULL THEN RETURN false; END IF;
  IF e.end_local IS NULL THEN RETURN true; END IF;
  end_wall:=end_wall+((first_instant AT TIME ZONE e.time_zone)-start_wall);
  last_instant:=app_internal.calendar_wall_instant(end_wall,e.time_zone,rule,
    CASE WHEN p_day=e.start_date AND end_wall=e.end_local THEN e.end_offset_minutes END);
  RETURN last_instant IS NOT NULL AND first_instant<last_instant;
END
$fn$;
REVOKE ALL ON FUNCTION app_internal.calendar_pattern_slot_available(uuid,date) FROM PUBLIC;

CREATE FUNCTION app_internal.calendar_apply_pattern() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  pattern jsonb:=NEW.changes->'pattern';
  anchor date;
  candidate date;
  cutoff date;
  step integer:=0;
BEGIN
  SELECT CASE WHEN NEW.scope='entire_series' THEN e.start_date ELSE NEW.original_date END
    INTO anchor FROM couple_calendar.events e WHERE e.id=NEW.series_event_id;
  IF NEW.scope='this_occurrence' OR NEW.changes-'pattern'<>'{}'::jsonb OR jsonb_typeof(pattern)<>'object'
    OR pattern-ARRAY['frequency','interval','count','endDate']<>'{}'::jsonb
    OR coalesce(pattern->>'frequency','') NOT IN ('daily','weekly','monthly','yearly')
    OR jsonb_typeof(pattern->'interval') IS DISTINCT FROM 'number'
    OR pattern->>'interval' !~ '^[1-9][0-9]?$' OR (pattern->>'interval')::integer>52
    OR (pattern ? 'count' AND (pattern ? 'endDate' OR jsonb_typeof(pattern->'count')<>'number'
        OR pattern->>'count' !~ '^[1-9][0-9]{0,3}$' OR (pattern->>'count')::integer>1000))
    OR (pattern ? 'endDate' AND (jsonb_typeof(pattern->'endDate')<>'string'
        OR pattern->>'endDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR (pattern->>'endDate')::date<anchor)) THEN
    RAISE EXCEPTION 'invalid recurrence pattern' USING ERRCODE='22023';
  END IF;
  SELECT coalesce((recurrence_rule->>'endDate')::date,'infinity'::date) INTO cutoff
    FROM couple_calendar.event_series WHERE event_id=NEW.series_event_id;
  -- Stop at the first usable day. Never scan an unbounded recurrence.
  LOOP
    candidate:=CASE pattern->>'frequency'
      WHEN 'daily' THEN anchor+step
      WHEN 'weekly' THEN anchor+7*step
      WHEN 'monthly' THEN (anchor+make_interval(months=>step))::date
      WHEN 'yearly' THEN (anchor+make_interval(years=>step))::date END;
    IF candidate>date '9999-12-31' OR candidate>cutoff OR NOT app_internal.calendar_pattern_matches(anchor,pattern,candidate) THEN
      RAISE EXCEPTION 'no remaining occurrences' USING ERRCODE='22023';
    END IF;
    EXIT WHEN app_internal.calendar_pattern_slot_available(NEW.series_event_id,candidate);
    step:=step+(pattern->>'interval')::integer;
  END LOOP;

  PERFORM FROM couple_calendar.event_reminder_configs c
    WHERE c.event_id=NEW.series_event_id AND c.occurrence_date>=anchor
      AND NOT app_internal.calendar_pattern_matches(anchor,pattern,c.occurrence_date)
    ORDER BY c.starts_at,c.offset_minutes DESC,c.id FOR UPDATE;
  -- The old key remains in history. Never move private reminder settings
  -- or source links to an unrelated day just because the ordinal matches.
  WITH retired AS (
    UPDATE couple_calendar.event_reminder_configs c SET enabled=false,
      state=CASE WHEN state='processed' THEN state ELSE 'cancelled' END
    WHERE c.event_id=NEW.series_event_id AND c.occurrence_date>=anchor
      AND NOT app_internal.calendar_pattern_matches(anchor,pattern,c.occurrence_date)
    RETURNING c.id,c.recipient_id
  )
  UPDATE account_platform.notifications n SET hidden_at=now()
    FROM retired r WHERE n.recipient_id=r.recipient_id AND n.dedup_key='m05:'||r.id::text AND n.hidden_at IS NULL;
  RETURN NEW;
END
$fn$;
CREATE TRIGGER calendar_pattern_guard BEFORE INSERT ON couple_calendar.event_occurrence_edits
  FOR EACH ROW WHEN (NEW.changes ? 'pattern') EXECUTE FUNCTION app_internal.calendar_apply_pattern();

DO $extend$
DECLARE
  original text:=pg_get_functiondef('app_internal.set_calendar_event_occurrence_edit(text,uuid,uuid,date,text,jsonb)'::regprocedure);
  revised text;
BEGIN
  revised:=replace(original,$old$key NOT IN ('title','category','description','status','timing')$old$,
                             $new$key NOT IN ('title','category','description','status','timing','pattern')$new$);
  IF revised=original THEN RAISE EXCEPTION 'Missing occurrence validation'; END IF;
  EXECUTE revised;

  original:=pg_get_functiondef('app_internal.record_calendar_occurrence_change(text,uuid,uuid,date,text,jsonb,jsonb,date,boolean)'::regprocedure);
  revised:=replace(original,'current_impact:=app_internal.calendar_occurrence_impact',
    $guard$IF NOT app_internal.calendar_matches_segment(p_event,p_day) THEN
      RAISE EXCEPTION 'calendar preview changed' USING ERRCODE='40001';
    END IF;
    current_impact:=app_internal.calendar_occurrence_impact$guard$);
  IF revised=original THEN RAISE EXCEPTION 'Missing calendar preview check'; END IF;
  EXECUTE revised;

  original:=pg_get_functiondef('app_internal.configure_calendar_reminders(text,uuid,uuid,date,bigint,bigint,timestamptz,timestamptz,integer[],boolean)'::regprocedure);
  revised:=replace(original,'IF series.event_id IS NULL THEN',
    $guard$IF series.event_id IS NOT NULL AND NOT app_internal.calendar_matches_segment(p_event,p_day) THEN
    RAISE EXCEPTION 'invalid reminder day' USING ERRCODE='22023';
  END IF;
  IF series.event_id IS NULL THEN$guard$);
  IF revised=original THEN RAISE EXCEPTION 'Missing reminder membership check'; END IF;
  EXECUTE revised;
END
$extend$;
REVOKE ALL ON FUNCTION app_internal.calendar_rule_segments(text,uuid),
  app_internal.calendar_pattern_matches(date,jsonb,date),app_internal.calendar_apply_pattern() FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.calendar_rule_segments(text,uuid) TO ourspace_runtime;
  END IF;
END
$grant$;
