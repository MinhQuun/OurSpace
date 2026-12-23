-- Serialize scoped occurrence edits with cancellation and reject stale edits
-- that would otherwise overwrite a cancellation committed by another actor.
DO $fence$
DECLARE
  target regprocedure := 'app_internal.set_calendar_event_occurrence_scope(text,uuid,uuid,date,text,date,boolean)'::regprocedure;
  definition text;
  result text;
BEGIN
  definition := pg_get_functiondef(target);
  result := replace(
    definition,
    '  IF p_scope=''this_occurrence'' THEN',
    '  IF NOT p_is_cancelled AND EXISTS (
    SELECT 1 FROM couple_calendar.event_occurrence_exceptions exception_row
    WHERE exception_row.series_event_id=p_series_event_id
      AND exception_row.original_date=p_original_date AND exception_row.is_cancelled
  ) THEN
    RAISE EXCEPTION ''occurrence was cancelled concurrently'' USING ERRCODE=''40001'';
  END IF;
  IF p_scope=''this_occurrence'' THEN'
  );
  IF definition = result THEN
    RAISE EXCEPTION 'Could not add occurrence cancellation fence';
  END IF;
  EXECUTE result;
END
$fence$;
