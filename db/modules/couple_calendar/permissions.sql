-- Couple Calendar / Permissions

ALTER TABLE ONLY couple_calendar.anniversaries FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.anniversary_reminders FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.busy_windows FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.event_attendance FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.event_occurrence_edits FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.event_occurrence_exceptions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.event_recurrence_commands FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.event_reminder_configs FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.event_revisions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.event_series FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.event_source_links FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.event_trash_recoveries FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.events FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.occurrence_history FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_calendar.personal_settings FORCE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.anniversaries ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.anniversary_reminders ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.busy_windows ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.event_attendance ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.event_occurrence_edits ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.event_occurrence_exceptions ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.event_recurrence_commands ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.event_reminder_configs ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.event_revisions ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.event_series ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.event_source_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.event_trash_recoveries ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.events ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.occurrence_history ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_calendar.personal_settings ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.add_calendar_source_event(p_hash TEXT, p_command UUID, p_source
    UUID, p_source_version BIGINT, p_title TEXT, p_category TEXT, p_description TEXT, p_status TEXT,
    p_schedule JSONB, p_location TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.add_calendar_source_event(p_hash TEXT, p_command UUID, p_source
    UUID, p_source_version BIGINT, p_title TEXT, p_category TEXT, p_description TEXT, p_status TEXT,
    p_schedule JSONB, p_location TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.anniversary_matches(original DATE, yearly BOOLEAN, policy TEXT,
    target DATE) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.apply_calendar_occurrence_change(p_hash TEXT, p_command UUID,
    p_event UUID, p_day DATE, p_scope TEXT, p_expected JSONB, p_changes JSONB, p_move DATE, p_cancel
    BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.apply_calendar_occurrence_change(p_hash TEXT, p_command UUID,
    p_event UUID, p_day DATE, p_scope TEXT, p_expected JSONB, p_changes JSONB, p_move DATE, p_cancel
    BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.apply_calendar_trash_transition()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.calendar_apply_pattern() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.calendar_busy_overlap(p_hash TEXT, p_start TIMESTAMP WITH TIME
    ZONE, p_end TIMESTAMP WITH TIME ZONE) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.calendar_busy_overlap(p_hash TEXT, p_start TIMESTAMP WITH TIME
    ZONE, p_end TIMESTAMP WITH TIME ZONE) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.calendar_busy_window(p_hash TEXT, p_event UUID, p_day DATE,
    p_version BIGINT, p_series_version BIGINT, p_start TIMESTAMP WITH TIME ZONE, p_end TIMESTAMP
    WITH TIME ZONE, p_enabled BOOLEAN, p_command UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.calendar_busy_window(p_hash TEXT, p_event UUID, p_day DATE,
    p_version BIGINT, p_series_version BIGINT, p_start TIMESTAMP WITH TIME ZONE, p_end TIMESTAMP
    WITH TIME ZONE, p_enabled BOOLEAN, p_command UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.calendar_edit_recipient_timezone(p_recipient UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.calendar_event_attributes(p_hash TEXT, p_event UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.calendar_event_attributes(p_hash TEXT, p_event UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.calendar_event_history(p_hash TEXT, p_event UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.calendar_event_history(p_hash TEXT, p_event UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.calendar_is_quiet(p_instant TIMESTAMP WITH TIME ZONE, p_zone
    TEXT, p_from INTEGER, p_until INTEGER) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.calendar_matches_segment(p_event UUID, p_day DATE)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.calendar_occurrence_impact(p_hash TEXT, p_event UUID, p_day DATE)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.calendar_occurrence_impact(p_hash TEXT, p_event UUID, p_day DATE)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.calendar_pattern_matches(anchor DATE, pattern JSONB, day_key
    DATE) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.calendar_pattern_slot_available(p_event UUID, p_day DATE)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.calendar_reminder_target(p_hash TEXT, p_event UUID, p_date DATE)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.calendar_reminder_target(p_hash TEXT, p_event UUID, p_date DATE)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.calendar_root_matches(a DATE, r JSONB, d DATE)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.calendar_rule_segments(p_hash TEXT, p_event UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.calendar_rule_segments(p_hash TEXT, p_event UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.calendar_search_context(p_hash TEXT, p_ids UUID[], p_from DATE,
    p_through DATE) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.calendar_search_context(p_hash TEXT, p_ids UUID[], p_from DATE,
    p_through DATE) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.calendar_source_review(p_hash TEXT, p_event UUID, p_link UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.calendar_source_review(p_hash TEXT, p_event UUID, p_link UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.calendar_space_writable(p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.calendar_wall_instant(wall TIMESTAMP WITHOUT TIME ZONE, ZONE
    TEXT, rule JSONB, preferred INTEGER) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.can_manage_calendar_event(p_session_hash TEXT, p_event UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.can_manage_calendar_event(p_session_hash TEXT, p_event UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.can_propose_calendar_source(p_hash TEXT, p_event UUID, p_link
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.can_resolve_calendar_source(p_hash TEXT, p_event UUID, p_link
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.can_unlink_event_source(p_hash TEXT, p_event UUID, p_link UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.can_unlink_event_source(p_hash TEXT, p_event UUID, p_link UUID)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.cancel_calendar_event(p_hash TEXT, p_command UUID, p_event UUID,
    p_expected_version BIGINT, p_scope TEXT, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.check_calendar_series_end() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.configure_calendar_reminders(p_hash TEXT, p_command UUID,
    p_event UUID, p_day DATE, p_version BIGINT, p_series_version BIGINT, p_start TIMESTAMP WITH TIME
    ZONE, p_end TIMESTAMP WITH TIME ZONE, p_offsets INTEGER[], p_enabled BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.configure_calendar_reminders(p_hash TEXT, p_command UUID, p_event
    UUID, p_day DATE, p_version BIGINT, p_series_version BIGINT, p_start TIMESTAMP WITH TIME ZONE,
    p_end TIMESTAMP WITH TIME ZONE, p_offsets INTEGER[], p_enabled BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.drop_calendar_schedule_proposal()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.edit_calendar_event(p_hash TEXT, p_command UUID, p_event UUID,
    p_expected_version BIGINT, p_title TEXT, p_category TEXT, p_description TEXT, p_is_all_day
    BOOLEAN, p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT
    TIME ZONE, p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local
    TIMESTAMP WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.edit_calendar_event(p_hash TEXT, p_command UUID, p_event UUID,
    p_expected_version BIGINT, p_title TEXT, p_category TEXT, p_description TEXT, p_is_all_day
    BOOLEAN, p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT
    TIME ZONE, p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local
    TIMESTAMP WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.edit_calendar_event(p_hash TEXT, p_command UUID, p_event UUID,
    p_expected_version BIGINT, p_title TEXT, p_category TEXT, p_description TEXT, p_is_all_day
    BOOLEAN, p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT
    TIME ZONE, p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local
    TIMESTAMP WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT,
    p_details JSONB) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.edit_calendar_event(p_hash TEXT, p_command UUID, p_event UUID,
    p_expected_version BIGINT, p_title TEXT, p_category TEXT, p_description TEXT, p_is_all_day
    BOOLEAN, p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT
    TIME ZONE, p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local
    TIMESTAMP WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT,
    p_details JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.fence_anniversary_reminders() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.invalidate_calendar_reminders()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.invite_calendar_participant(p_session_hash TEXT, p_event UUID,
    p_participant UUID, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.invite_calendar_participant(p_session_hash TEXT, p_event UUID,
    p_participant UUID, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.link_calendar_source(p_hash TEXT, p_command UUID, p_event UUID,
    p_source UUID, p_purpose TEXT, p_scope TEXT, p_occurrence DATE, p_event_version BIGINT,
    p_source_version BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.link_calendar_source(p_hash TEXT, p_command UUID, p_event UUID,
    p_source UUID, p_purpose TEXT, p_scope TEXT, p_occurrence DATE, p_event_version BIGINT,
    p_source_version BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_calendar_event_diary_links(p_hash TEXT, p_event UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_calendar_event_diary_links(p_hash TEXT, p_event UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_calendar_event_media(p_session_hash TEXT, p_event_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_calendar_event_media(p_session_hash TEXT, p_event_id UUID)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_calendar_event_occurrence_edits(p_session_hash TEXT,
    p_series_event_id UUID, p_from DATE, p_through DATE) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_calendar_event_occurrence_edits(p_session_hash TEXT,
    p_series_event_id UUID, p_from DATE, p_through DATE) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_calendar_event_recurrence(p_session_hash TEXT, p_from DATE,
    p_through DATE) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_calendar_event_recurrence(p_session_hash TEXT, p_from DATE,
    p_through DATE) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_calendar_event_revisions(p_session_hash TEXT, p_event UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_calendar_event_sources(p_hash TEXT, p_event UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_calendar_event_sources(p_hash TEXT, p_event UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_calendar_events(p_session_hash TEXT, p_from DATE, p_through
    DATE) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_calendar_events(p_session_hash TEXT, p_from DATE, p_through
    DATE) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.lock_calendar_write(p_hash TEXT, p_event UUID, p_source UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.mark_calendar_source_pending()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.my_anniversary_reminders(p_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.my_anniversary_reminders(p_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.on_calendar_event_purged() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.process_anniversary_reminders(p_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.process_anniversary_reminders(p_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.process_due_calendar_reminders(p_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.process_due_calendar_reminders(p_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_calendar_event_detail(p_session_hash TEXT, p_event UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_calendar_event_detail(p_session_hash TEXT, p_event UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_calendar_preferences(p_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_calendar_preferences(p_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_calendar_reminders(p_hash TEXT, p_event UUID, p_day DATE)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_calendar_reminders(p_hash TEXT, p_event UUID, p_day DATE) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.record_calendar_attendance_change()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.record_calendar_event_revision()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.record_calendar_occurrence_change(p_hash TEXT, p_command UUID,
    p_event UUID, p_day DATE, p_scope TEXT, p_expected JSONB, p_changes JSONB, p_move DATE, p_cancel
    BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.register_anniversary(p_session_hash TEXT, p_command UUID, p_name
    TEXT, p_type TEXT, p_original_date DATE, p_reference_timezone TEXT, p_yearly BOOLEAN,
    p_feb_29_policy TEXT, p_counter_mode TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_anniversary(p_session_hash TEXT, p_command UUID, p_name
    TEXT, p_type TEXT, p_original_date DATE, p_reference_timezone TEXT, p_yearly BOOLEAN,
    p_feb_29_policy TEXT, p_counter_mode TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_calendar_event(p_session_hash TEXT, p_command UUID,
    p_title TEXT, p_category TEXT, p_description TEXT, p_status TEXT, p_is_all_day BOOLEAN,
    p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT TIME ZONE,
    p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local TIMESTAMP
    WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_calendar_event(p_session_hash TEXT, p_command UUID,
    p_title TEXT, p_category TEXT, p_description TEXT, p_status TEXT, p_is_all_day BOOLEAN,
    p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT TIME ZONE,
    p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local TIMESTAMP
    WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_calendar_event_with_recurrence(p_session_hash TEXT,
    p_command UUID, p_title TEXT, p_category TEXT, p_description TEXT, p_status TEXT, p_is_all_day
    BOOLEAN, p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT
    TIME ZONE, p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local
    TIMESTAMP WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT,
    p_recurrence_rule JSONB) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_calendar_event_with_recurrence(p_session_hash TEXT,
    p_command UUID, p_title TEXT, p_category TEXT, p_description TEXT, p_status TEXT, p_is_all_day
    BOOLEAN, p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT
    TIME ZONE, p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local
    TIMESTAMP WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT,
    p_recurrence_rule JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_calendar_event_with_recurrence(p_hash TEXT, p_command
    UUID, p_title TEXT, p_category TEXT, p_description TEXT, p_status TEXT, p_is_all_day BOOLEAN,
    p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT TIME ZONE,
    p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local TIMESTAMP
    WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT, p_rule
    JSONB, p_location TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_calendar_event_with_recurrence(p_hash TEXT, p_command
    UUID, p_title TEXT, p_category TEXT, p_description TEXT, p_status TEXT, p_is_all_day BOOLEAN,
    p_start_date DATE, p_end_date DATE, p_time_zone TEXT, p_start_local TIMESTAMP WITHOUT TIME ZONE,
    p_start_at TIMESTAMP WITH TIME ZONE, p_start_offset_minutes SMALLINT, p_end_local TIMESTAMP
    WITHOUT TIME ZONE, p_end_at TIMESTAMP WITH TIME ZONE, p_end_offset_minutes SMALLINT, p_rule
    JSONB, p_location TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.release_purged_calendar_links(p_event UUID, p_owner UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_anniversary_reminders(p_hash TEXT, p_command UUID, p_id UUID,
    p_revision BIGINT, p_days INTEGER[]) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_anniversary_reminders(p_hash TEXT, p_command UUID, p_id UUID,
    p_revision BIGINT, p_days INTEGER[]) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_calendar_event_attendance(p_session_hash TEXT, p_event UUID,
    p_response TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_calendar_event_attendance(p_session_hash TEXT, p_event UUID,
    p_response TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_calendar_event_exception(p_session_hash TEXT, p_command UUID,
    p_series_event_id UUID, p_original_date DATE, p_override_start_date DATE, p_is_cancelled BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_calendar_event_occurrence_edit(p_session_hash TEXT,
    p_command UUID, p_series_event_id UUID, p_original_date DATE, p_scope TEXT, p_changes JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_calendar_event_occurrence_scope(p_session_hash TEXT,
    p_command UUID, p_series_event_id UUID, p_original_date DATE, p_scope TEXT,
    p_override_start_date DATE, p_is_cancelled BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.sync_calendar_source_time(p_hash TEXT, p_command UUID, p_event
    UUID, p_link UUID, p_event_version BIGINT, p_link_version BIGINT, p_source_version BIGINT,
    p_action TEXT, p_schedule JSONB) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.sync_calendar_source_time(p_hash TEXT, p_command UUID, p_event
    UUID, p_link UUID, p_event_version BIGINT, p_link_version BIGINT, p_source_version BIGINT,
    p_action TEXT, p_schedule JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.trash_calendar_event(p_hash TEXT, p_command UUID, p_event UUID,
    p_expected_version BIGINT, p_scope TEXT, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.trash_calendar_event(p_hash TEXT, p_command UUID, p_event UUID,
    p_expected_version BIGINT, p_scope TEXT, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.trash_calendar_event_0299(p_hash TEXT, p_command UUID, p_event
    UUID, p_expected_version BIGINT, p_scope TEXT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.unlink_calendar_source(p_hash TEXT, p_command UUID, p_link UUID,
    p_expected_version BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.unlink_calendar_source(p_hash TEXT, p_command UUID, p_event UUID,
    p_link UUID, p_expected_version BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.unlink_calendar_source(p_hash TEXT, p_command UUID, p_event UUID,
    p_link UUID, p_expected_version BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_anniversary_original_date(p_session_hash TEXT, p_command
    UUID, p_anniversary UUID, p_version BIGINT, p_original_date DATE)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_anniversary_original_date(p_session_hash TEXT, p_command
    UUID, p_anniversary UUID, p_version BIGINT, p_original_date DATE) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_calendar_preferences(p_hash TEXT, p_command UUID,
    p_expected BIGINT, p_week_start TEXT, p_default_view TEXT, p_show_personal BOOLEAN,
    p_show_shared BOOLEAN, p_show_counter BOOLEAN, p_offsets INTEGER[])
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_calendar_preferences(p_hash TEXT, p_command UUID,
    p_expected BIGINT, p_week_start TEXT, p_default_view TEXT, p_show_personal BOOLEAN,
    p_show_shared BOOLEAN, p_show_counter BOOLEAN, p_offsets INTEGER[]) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.valid_calendar_schedule(p JSONB)
    FROM PUBLIC;
