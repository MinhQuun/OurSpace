-- M05 CC-10. Scope uses the original key, even for moved occurrences.
-- Only materialized exceptions, edits, pending personal reminders and visible
-- references are counted. An open series never needs to be expanded here.
CREATE FUNCTION app_internal.calendar_occurrence_impact(p_hash text,p_event uuid,p_day date)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  WITH series AS MATERIALIZED (
    SELECT e.id,e.version AS event_version,s.version AS series_version,
      e.start_date,(s.recurrence_rule->>'endDate')::date AS last_date
    FROM couple_calendar.events e JOIN couple_calendar.event_series s ON s.event_id=e.id
    WHERE e.id=p_event AND e.status IN ('tentative','confirmed')
      AND app_internal.can_manage_calendar_event(p_hash,e.id)
      AND p_day BETWEEN e.start_date AND coalesce((s.recurrence_rule->>'endDate')::date,'infinity'::date)
  ), facts AS MATERIALIZED (
    SELECT x.original_date AS day,CASE WHEN x.is_cancelled THEN 'cancelled' ELSE 'moved' END AS kind
    FROM couple_calendar.event_occurrence_exceptions x JOIN series s ON s.id=x.series_event_id
    UNION ALL
    SELECT DISTINCT d.original_date,'edited'
    FROM couple_calendar.event_occurrence_edits d JOIN series s ON s.id=d.series_event_id
    WHERE d.scope='this_occurrence'
    UNION ALL
    SELECT c.occurrence_date,'reminder'
    FROM couple_calendar.event_reminder_configs c JOIN series s ON s.id=c.event_id
    WHERE c.recipient_id=app_internal.session_actor(p_hash) AND c.enabled AND c.state IN ('scheduled','deferred')
    UNION ALL
    SELECT l.occurrence_key,l.source_module
    FROM series s CROSS JOIN LATERAL app_internal.list_calendar_event_sources(p_hash,s.id) l
    UNION ALL
    SELECT NULL::date,'M02'
    FROM series s CROSS JOIN LATERAL app_internal.list_calendar_event_media(p_hash,s.id) m
  )
  SELECT jsonb_object_agg(bounds.scope,jsonb_build_object(
    'originalDate',p_day,'scope',bounds.scope,'eventVersion',s.event_version::text,
    'seriesVersion',s.series_version::text,'moved',totals.moved,'cancelled',totals.cancelled,
    'edited',totals.edited,'reminders',totals.reminders,'plans',totals.plans,
    'activities',totals.activities,'references',totals.other_links))
  FROM series s
  CROSS JOIN LATERAL (VALUES
    ('this_occurrence',p_day,p_day),
    ('this_and_following',p_day,s.last_date),
    ('entire_series',s.start_date,s.last_date)
  ) bounds(scope,first_day,last_day)
  CROSS JOIN LATERAL (
    SELECT count(*) FILTER (WHERE kind='moved') AS moved,
      count(*) FILTER (WHERE kind='cancelled') AS cancelled,
      count(*) FILTER (WHERE kind='edited') AS edited,
      count(*) FILTER (WHERE kind='reminder') AS reminders,
      count(*) FILTER (WHERE kind='M03') AS plans,
      count(*) FILTER (WHERE kind='M04') AS activities,
      count(*) FILTER (WHERE kind IN ('M01','M02')) AS other_links
    FROM facts WHERE day IS NULL OR day BETWEEN bounds.first_day AND coalesce(bounds.last_day,'infinity'::date)
  ) totals
$fn$;

-- Serialize with move/cancel and preserve the original receipt validation on replay.
CREATE FUNCTION app_internal.apply_calendar_occurrence_change(
  p_hash text,p_command uuid,p_event uuid,p_day date,p_scope text,p_expected jsonb,
  p_changes jsonb,p_move date,p_cancel boolean
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  current_impact jsonb;
BEGIN
  IF actor IS NULL OR NOT app_internal.can_manage_calendar_event(p_hash,p_event) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  IF p_scope IS NULL OR p_scope NOT IN ('this_occurrence','this_and_following','entire_series')
    OR (p_expected IS NOT NULL AND jsonb_typeof(p_expected) IS DISTINCT FROM 'object')
    OR (p_changes IS NOT NULL AND (p_cancel IS NOT NULL OR p_move IS NOT NULL)) THEN
    RAISE EXCEPTION 'invalid calendar preview' USING ERRCODE='22023';
  END IF;
  PERFORM app_internal.lock_calendar_write(p_hash,p_event);
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  PERFORM FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  PERFORM FROM couple_calendar.event_series WHERE event_id=p_event FOR UPDATE;
  IF NOT app_internal.can_manage_calendar_event(p_hash,p_event) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (SELECT FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command) THEN
    current_impact:=app_internal.calendar_occurrence_impact(p_hash,p_event,p_day)->p_scope;
    IF current_impact IS NULL AND p_day>(SELECT (recurrence_rule->>'endDate')::date
        FROM couple_calendar.event_series WHERE event_id=p_event) THEN
      RAISE EXCEPTION 'occurrence outside series' USING ERRCODE='22023';
    END IF;
    IF p_changes ? 'status' THEN
      RAISE EXCEPTION 'use calendar lifecycle command' USING ERRCODE='22023';
    END IF;
    IF p_expected IS NULL OR current_impact IS DISTINCT FROM p_expected OR EXISTS (
      SELECT FROM couple_calendar.event_occurrence_exceptions
      WHERE series_event_id=p_event AND original_date=p_day AND is_cancelled
    ) THEN
      RAISE EXCEPTION 'calendar preview changed' USING ERRCODE='40001';
    END IF;
  END IF;
  IF p_changes IS NOT NULL THEN
    RETURN app_internal.set_calendar_event_occurrence_edit(p_hash,p_command,p_event,p_day,p_scope,p_changes);
  END IF;
  RETURN app_internal.set_calendar_event_occurrence_scope(p_hash,p_command,p_event,p_day,p_scope,p_move,p_cancel);
END
$fn$;

REVOKE ALL ON FUNCTION app_internal.calendar_occurrence_impact(text,uuid,date),
  app_internal.apply_calendar_occurrence_change(text,uuid,uuid,date,text,jsonb,jsonb,date,boolean) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.set_calendar_event_exception(text,uuid,uuid,date,date,boolean),
      app_internal.set_calendar_event_occurrence_scope(text,uuid,uuid,date,text,date,boolean),
      app_internal.set_calendar_event_occurrence_edit(text,uuid,uuid,date,text,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.calendar_occurrence_impact(text,uuid,date),
      app_internal.apply_calendar_occurrence_change(text,uuid,uuid,date,text,jsonb,jsonb,date,boolean) TO ourspace_runtime;
  END IF;
END
$grant$;
