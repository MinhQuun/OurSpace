-- Media Library / Indexes

CREATE INDEX album_items_album ON media_library.album_items USING btree (album_id, added_at DESC);

CREATE INDEX album_items_media ON media_library.album_items USING btree (media_id);

CREATE INDEX albums_created_by ON media_library.albums USING btree (created_by, created_at DESC);

CREATE INDEX media_capture_local_page ON media_library.media USING btree (((captured_local_at)::DATE),
    created_at DESC, id DESC) WHERE (captured_local_at IS NOT NULL);

CREATE INDEX media_capture_timeline_page ON media_library.media USING btree (captured_local_at DESC,
    created_at DESC, id DESC) WHERE (captured_local_at IS NOT NULL);

CREATE INDEX media_export_artifacts_cleanup ON media_library.media_export_artifacts
    USING btree (expires_at, job_id, part_number);

CREATE INDEX media_export_items_pending ON media_library.media_export_items
    USING btree (job_id, ordinal) WHERE (state = 'pending'::TEXT);

CREATE INDEX media_export_jobs_actor_created ON media_library.media_export_jobs
    USING btree (actor_id, created_at DESC, id DESC);

CREATE INDEX media_export_jobs_claimable ON media_library.media_export_jobs
    USING btree (status, created_at, id) WHERE (status = ANY (ARRAY['queued'::TEXT, 'processing'::TEXT]));

CREATE INDEX media_memory_timeline_page ON media_library.media USING btree (memory_date DESC,
    created_at DESC, id DESC) WHERE (memory_date IS NOT NULL);

CREATE INDEX media_recent_page ON media_library.media USING btree (created_at DESC, id DESC);

CREATE INDEX media_uploaded_by ON media_library.media USING btree (uploaded_by, created_at DESC);

CREATE UNIQUE INDEX media_usage_active_identity ON media_library.media_usage_links
    USING btree (media_id, COALESCE(variant_id, '00000000-0000-0000-0000-000000000000'::UUID),
    consumer_module, consumer_resource_id, placement_id, usage_type)
    WHERE (revoked_at IS NULL);

CREATE INDEX media_usage_consumer_active ON media_library.media_usage_links
    USING btree (consumer_module, consumer_resource_id, placement_id)
    WHERE (revoked_at IS NULL);

CREATE INDEX media_usage_media_active ON media_library.media_usage_links
    USING btree (media_id, created_at DESC, id DESC) WHERE (revoked_at IS NULL);

CREATE UNIQUE INDEX upload_created_media ON media_library.upload_items
    USING btree (media_id) WHERE (NOT reused);

CREATE INDEX upload_items_owner ON media_library.upload_items USING btree (owner_id, created_at, id);

CREATE INDEX upload_items_pending_owner ON media_library.upload_items
    USING btree (owner_id, id DESC) WHERE (media_id IS NULL);
