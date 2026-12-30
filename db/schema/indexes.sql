-- Schema / Indexes

CREATE INDEX auth_rate_buckets_by_window ON app_internal.auth_rate_buckets
    USING btree (window_start);

CREATE INDEX binary_original_content ON app_internal.binary_objects
    USING btree (sha256, byte_size) WHERE (purpose = 'original'::TEXT);

CREATE INDEX calendar_activity_by_resource ON app_internal.audit_events
    USING btree (resource_id, recorded_at DESC) WHERE (module = ANY (ARRAY['M05'::TEXT, 'M10'::TEXT]));

CREATE INDEX outbox_pending ON app_internal.outbox USING btree (available_at, created_at)
    WHERE (completed_at IS NULL);
