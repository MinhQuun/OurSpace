-- Couple Calendar / Foreign Keys

ALTER TABLE ONLY couple_calendar.anniversaries
    ADD CONSTRAINT anniversaries_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.anniversaries
    ADD CONSTRAINT anniversaries_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.anniversary_reminders
    ADD CONSTRAINT anniversary_reminders_anniversary_id_fkey FOREIGN KEY (anniversary_id)
        REFERENCES couple_calendar.anniversaries(id);

ALTER TABLE ONLY couple_calendar.anniversary_reminders
    ADD CONSTRAINT anniversary_reminders_grant_id_fkey FOREIGN KEY (grant_id)
        REFERENCES account_platform.resource_grants(id);

ALTER TABLE ONLY couple_calendar.anniversary_reminders
    ADD CONSTRAINT anniversary_reminders_recipient_id_fkey FOREIGN KEY (recipient_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY couple_calendar.busy_windows
    ADD CONSTRAINT busy_windows_event_id_fkey FOREIGN KEY (event_id)
        REFERENCES couple_calendar.events(id) ON DELETE CASCADE;

ALTER TABLE ONLY couple_calendar.busy_windows
    ADD CONSTRAINT busy_windows_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_attendance
    ADD CONSTRAINT event_attendance_event_id_fkey FOREIGN KEY (event_id)
        REFERENCES couple_calendar.events(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_attendance
    ADD CONSTRAINT event_attendance_grant_id_fkey FOREIGN KEY (grant_id)
        REFERENCES account_platform.resource_grants(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_attendance
    ADD CONSTRAINT event_attendance_invited_by_account_id_fkey FOREIGN KEY (invited_by_account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_attendance
    ADD CONSTRAINT event_attendance_participant_id_fkey FOREIGN KEY (participant_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_occurrence_edits
    ADD CONSTRAINT event_occurrence_edits_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_occurrence_edits
    ADD CONSTRAINT event_occurrence_edits_series_event_id_fkey FOREIGN KEY (series_event_id)
        REFERENCES couple_calendar.event_series(event_id) ON DELETE CASCADE;

ALTER TABLE ONLY couple_calendar.event_occurrence_exceptions
    ADD CONSTRAINT event_occurrence_exceptions_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_occurrence_exceptions
    ADD CONSTRAINT event_occurrence_exceptions_series_event_id_fkey FOREIGN KEY (series_event_id)
        REFERENCES couple_calendar.event_series(event_id) ON DELETE CASCADE;

ALTER TABLE ONLY couple_calendar.event_recurrence_commands
    ADD CONSTRAINT event_recurrence_commands_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_recurrence_commands
    ADD CONSTRAINT event_recurrence_commands_event_id_fkey FOREIGN KEY (event_id)
        REFERENCES account_platform.resources(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_reminder_configs
    ADD CONSTRAINT event_reminder_configs_event_id_fkey FOREIGN KEY (event_id)
        REFERENCES couple_calendar.events(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_reminder_configs
    ADD CONSTRAINT event_reminder_configs_grant_id_fkey FOREIGN KEY (grant_id)
        REFERENCES account_platform.resource_grants(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_reminder_configs
    ADD CONSTRAINT event_reminder_configs_recipient_id_fkey FOREIGN KEY (recipient_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_revisions
    ADD CONSTRAINT event_revisions_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_revisions
    ADD CONSTRAINT event_revisions_event_id_fkey FOREIGN KEY (event_id)
        REFERENCES couple_calendar.events(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_series
    ADD CONSTRAINT event_series_event_id_fkey FOREIGN KEY (event_id)
        REFERENCES couple_calendar.events(id) ON DELETE CASCADE;

ALTER TABLE ONLY couple_calendar.event_source_links
    ADD CONSTRAINT event_source_links_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_source_links
    ADD CONSTRAINT event_source_links_event_id_fkey FOREIGN KEY (event_id)
        REFERENCES couple_calendar.events(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_source_links
    ADD CONSTRAINT event_source_links_source_resource_id_fkey FOREIGN KEY (source_resource_id)
        REFERENCES account_platform.resources(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_source_links
    ADD CONSTRAINT event_source_links_updated_by_fkey FOREIGN KEY (updated_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_trash_recoveries
    ADD CONSTRAINT event_trash_recoveries_event_id_fkey FOREIGN KEY (event_id)
        REFERENCES couple_calendar.events(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.event_trash_recoveries
    ADD CONSTRAINT event_trash_recoveries_trash_item_id_fkey FOREIGN KEY (trash_item_id)
        REFERENCES account_platform.trashed_items(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.events
    ADD CONSTRAINT events_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.events
    ADD CONSTRAINT events_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES account_platform.accounts(
        id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_calendar.occurrence_history
    ADD CONSTRAINT occurrence_history_actor_id_command_id_fkey FOREIGN KEY (actor_id, command_id)
        REFERENCES app_internal.command_receipts(actor_id, command_id);

ALTER TABLE ONLY couple_calendar.personal_settings
    ADD CONSTRAINT personal_settings_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;
