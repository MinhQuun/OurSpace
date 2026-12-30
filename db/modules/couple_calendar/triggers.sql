-- Couple Calendar / Triggers

CREATE TRIGGER calendar_attendance_changed AFTER INSERT OR UPDATE ON couple_calendar.event_attendance
    FOR EACH ROW EXECUTE FUNCTION app_internal.record_calendar_attendance_change();

CREATE TRIGGER calendar_event_revision_insert AFTER INSERT ON couple_calendar.events FOR EACH ROW
    EXECUTE FUNCTION app_internal.record_calendar_event_revision();

CREATE TRIGGER calendar_event_revision_update AFTER UPDATE OF version, status, title, description,
    start_date, end_date, start_local, start_at, end_local, end_at, time_zone, is_all_day, category
    ON couple_calendar.events FOR EACH ROW WHEN ((new.version IS DISTINCT
    FROM old.version)) EXECUTE FUNCTION app_internal.record_calendar_event_revision();

CREATE TRIGGER calendar_event_timing_pending AFTER UPDATE OF is_all_day, start_date, end_date,
    time_zone, start_local, start_at, start_offset_minutes, end_local, end_at, end_offset_minutes ON
    couple_calendar.events FOR EACH ROW WHEN (((old.is_all_day IS DISTINCT
    FROM new.is_all_day) OR (old.start_date IS DISTINCT FROM new.start_date)
    OR (old.end_date IS DISTINCT FROM new.end_date) OR (old.time_zone IS DISTINCT
    FROM new.time_zone) OR (old.start_local IS DISTINCT FROM new.start_local)
    OR (old.start_at IS DISTINCT FROM new.start_at) OR (old.start_offset_minutes IS DISTINCT
    FROM new.start_offset_minutes) OR (old.end_local IS DISTINCT FROM new.end_local)
    OR (old.end_at IS DISTINCT FROM new.end_at) OR (old.end_offset_minutes IS DISTINCT
    FROM new.end_offset_minutes))) EXECUTE FUNCTION app_internal.mark_calendar_source_pending();

CREATE TRIGGER calendar_pattern_guard BEFORE INSERT ON couple_calendar.event_occurrence_edits FOR
    EACH ROW WHEN ((new.changes ? 'pattern'::TEXT)) EXECUTE FUNCTION app_internal.calendar_apply_pattern
    ();

CREATE TRIGGER calendar_series_end_bound BEFORE INSERT OR UPDATE OF recurrence_rule ON
    couple_calendar.event_series FOR EACH ROW EXECUTE FUNCTION app_internal.check_calendar_series_end
    ();

CREATE TRIGGER discard_proposal_on_unlink BEFORE UPDATE OF state ON couple_calendar.event_source_links
    FOR EACH ROW WHEN ((new.state = 'unlinked'::TEXT)) EXECUTE FUNCTION app_internal.drop_calendar_schedule_proposal
    ();

CREATE TRIGGER fence_event_reminder AFTER UPDATE ON couple_calendar.events FOR EACH ROW
    WHEN (((new.status = ANY (ARRAY['cancelled'::TEXT, 'completed'::TEXT]))
    OR (new.start_at IS DISTINCT FROM old.start_at) OR (new.start_date <> old.start_date)
    OR (new.end_at IS DISTINCT FROM old.end_at) OR (new.end_date IS DISTINCT
    FROM old.end_date))) EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();

CREATE TRIGGER fence_reminder_edit AFTER INSERT ON couple_calendar.event_occurrence_edits FOR EACH
    ROW WHEN ((((new.changes ->> 'status'::TEXT) = ANY (ARRAY['cancelled'::TEXT, 'completed'::TEXT]))
    OR (new.changes ? 'timing'::TEXT))) EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();

CREATE TRIGGER fence_reminder_exception AFTER INSERT OR UPDATE ON couple_calendar.event_occurrence_exceptions
    FOR EACH ROW EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();

CREATE TRIGGER fence_reminder_rule AFTER UPDATE OF recurrence_rule ON couple_calendar.event_series
    FOR EACH ROW WHEN ((new.recurrence_rule <> old.recurrence_rule)) EXECUTE FUNCTION app_internal.invalidate_calendar_reminders
    ();
