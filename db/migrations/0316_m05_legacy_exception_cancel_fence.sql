-- Keep the legacy single-occurrence entry point serialized with scoped edits,
-- and prevent it from clearing a cancellation committed by a newer command.
DO $fence$
DECLARE
  target regprocedure := 'app_internal.set_calendar_event_exception(text,uuid,uuid,date,date,boolean)'::regprocedure;
  definition text;
  result text;
BEGIN
  definition := pg_get_functiondef(target);
  result := replace(
    definition,
    '  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||'':''||p_command::text,0));',
    '  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||'':''||p_command::text,0));
  PERFORM 1 FROM couple_calendar.event_series WHERE event_id=p_series_event_id FOR UPDATE;'
  );
  IF definition = result THEN
    RAISE EXCEPTION 'Could not serialize legacy occurrence edits';
  END IF;
  definition := result;
  result := replace(
    definition,
    '  INSERT INTO couple_calendar.event_occurrence_exceptions(series_event_id,original_date,override_start_date,is_cancelled,created_by)',
    '  IF NOT p_is_cancelled AND EXISTS (
    SELECT 1 FROM couple_calendar.event_occurrence_exceptions exception_row
    WHERE exception_row.series_event_id=p_series_event_id
      AND exception_row.original_date=p_original_date AND exception_row.is_cancelled
  ) THEN
    RAISE EXCEPTION ''occurrence was cancelled concurrently'' USING ERRCODE=''40001'';
  END IF;
  INSERT INTO couple_calendar.event_occurrence_exceptions(series_event_id,original_date,override_start_date,is_cancelled,created_by)'
  );
  IF definition = result THEN
    RAISE EXCEPTION 'Could not add legacy occurrence cancellation fence';
  END IF;
  EXECUTE result;
END
$fence$;
