-- Reject invalid bounds for every writer, including the two create overloads.
CREATE FUNCTION app_internal.check_calendar_series_end()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF NEW.recurrence_rule ? 'endDate' AND (
    NEW.recurrence_rule->>'endDate' IS NULL OR
    (NEW.recurrence_rule->>'endDate')::date < (
      SELECT start_date FROM couple_calendar.events WHERE id=NEW.event_id
    )
  ) THEN
    RAISE EXCEPTION 'series end precedes start' USING ERRCODE='22023';
  END IF;
  RETURN NEW;
EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow THEN
  RAISE EXCEPTION 'invalid series end date' USING ERRCODE='22023';
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.check_calendar_series_end() FROM PUBLIC;
CREATE TRIGGER calendar_series_end_bound
  BEFORE INSERT OR UPDATE OF recurrence_rule ON couple_calendar.event_series
  FOR EACH ROW EXECUTE FUNCTION app_internal.check_calendar_series_end();
