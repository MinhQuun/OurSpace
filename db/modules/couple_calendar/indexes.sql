-- Couple Calendar / Indexes

CREATE INDEX busy_window_space ON couple_calendar.busy_windows USING btree (space_id, ends_at);

CREATE UNIQUE INDEX event_source_links_active_purpose_uq ON couple_calendar.event_source_links
    USING btree (source_resource_id, purpose) WHERE (state = ANY (ARRAY['linked'::TEXT,
    'pending_sync'::TEXT, 'conflict'::TEXT]));

CREATE INDEX event_source_links_event_idx ON couple_calendar.event_source_links
    USING btree (event_id, state, created_at);

CREATE INDEX events_owner_date ON couple_calendar.events USING btree (owner_id, start_date, id);

CREATE INDEX events_start_at ON couple_calendar.events USING btree (start_at, id)
    WHERE (start_at IS NOT NULL);

CREATE INDEX m05_anniversaries_owner_date ON couple_calendar.anniversaries
    USING btree (owner_id, original_date, id);

CREATE INDEX m05_event_series_rule_frequency ON couple_calendar.event_series
    USING btree (((recurrence_rule ->> 'frequency'::TEXT)));

CREATE INDEX m05_occurrence_edits_lookup ON couple_calendar.event_occurrence_edits
    USING btree (series_event_id, original_date, created_at DESC);

CREATE INDEX m05_reminders_by_recipient ON couple_calendar.event_reminder_configs
    USING btree (recipient_id, starts_at) WHERE (state = ANY (ARRAY['scheduled'::TEXT, 'deferred'::TEXT]));
