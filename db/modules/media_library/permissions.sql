-- Media Library / Permissions

ALTER TABLE ONLY media_library.album_items FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.albums FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.media FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.media_copy_sources FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.media_export_artifacts FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.media_export_items FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.media_export_jobs FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.media_export_part_checkpoints FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.media_usage_links FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.media_variants FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.upload_items FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY media_library.upload_separate_decisions FORCE ROW LEVEL SECURITY;

ALTER TABLE media_library.album_items ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.albums ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media_copy_sources ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media_export_artifacts ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media_export_items ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media_export_jobs ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media_export_part_checkpoints ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media_favorites ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media_tags ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media_usage_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.media_variants ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.tags ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.upload_items ENABLE ROW LEVEL SECURITY;

ALTER TABLE media_library.upload_separate_decisions ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.add_media_to_album(p_session_hash TEXT, p_command UUID,
    p_album_id UUID, p_media_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.add_media_to_album_decision(p_session_hash TEXT, p_command UUID,
    p_album UUID, p_media UUID, p_mode TEXT, p_source_version BIGINT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.add_media_to_album_decision(p_session_hash TEXT, p_command UUID,
    p_album UUID, p_media UUID, p_mode TEXT, p_source_version BIGINT, p_confirmed BOOLEAN,
    p_can_download BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.album_can_trash(p_session_hash TEXT, p_album UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.album_gallery_page(p_session_hash TEXT, p_scope TEXT, p_search
    TEXT, p_sort TEXT, p_after_key TEXT, p_after_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.album_gallery_page(p_session_hash TEXT, p_scope TEXT, p_search
    TEXT, p_sort TEXT, p_after_key TEXT, p_after_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.apply_album_trash_transition()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.begin_media_upload(p_session_hash TEXT, p_command UUID, p_title
    TEXT, p_mime TEXT, p_size BIGINT, p_sha TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.begin_media_upload_with_name(p_session_hash TEXT, p_command UUID,
    p_title TEXT, p_original_name TEXT, p_mime TEXT, p_size BIGINT, p_sha TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.begin_media_variant(p_session_hash TEXT, p_command UUID, p_media
    UUID, p_expected_version BIGINT, p_source_variant UUID, p_recipe JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.build_live_export_bundle(p_session_hash TEXT, p_job
    account_platform.export_jobs, p_manifest account_platform.export_manifests)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.can_read_media_usage_consumer(p_session_hash TEXT,
    p_consumer_module TEXT, p_consumer_resource_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.can_remove_cancelled_media_export_artifact(p_job UUID, p_object
    UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.can_remove_cancelled_media_export_artifact(p_job UUID, p_object
    UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.can_write_media_usage_consumer(p_session_hash TEXT,
    p_consumer_module TEXT, p_consumer_resource_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.cancel_media_export_request(p_session_hash TEXT, p_job UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.cancel_media_upload(p_session_hash TEXT, p_upload UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.claim_expired_media_export_artifacts(p_limit INTEGER)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.claim_expired_media_export_artifacts(p_limit INTEGER) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.claim_media_export_job(p_lease_seconds INTEGER)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.claim_media_export_job(p_lease_seconds INTEGER) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.claim_media_export_orphan_cleanup(p_limit INTEGER)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.claim_media_export_orphan_cleanup(p_limit INTEGER) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.commit_media_export_upload() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.complete_media_export_job(p_job UUID, p_lease UUID, p_object
    UUID, p_byte_size BIGINT, p_sha256 TEXT, p_media_ids UUID[], p_expires TIMESTAMP WITH TIME ZONE)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.complete_media_export_job(p_job UUID, p_lease UUID, p_object UUID,
    p_byte_size BIGINT, p_sha256 TEXT, p_media_ids UUID[], p_expires TIMESTAMP WITH TIME ZONE) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.complete_media_export_library_part(p_job UUID, p_lease UUID,
    p_part INTEGER, p_object UUID, p_byte_size BIGINT, p_sha256 TEXT, p_exported_ids UUID[],
    p_skipped_ids UUID[], p_cursor BIGINT, p_expires TIMESTAMP WITH TIME ZONE)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.complete_media_export_library_part(p_job UUID, p_lease UUID,
    p_part INTEGER, p_object UUID, p_byte_size BIGINT, p_sha256 TEXT, p_exported_ids UUID[],
    p_skipped_ids UUID[], p_cursor BIGINT, p_expires TIMESTAMP WITH TIME ZONE) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.copy_media_memory_date() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.copy_media_tags() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_media_export_request(p_session_hash TEXT, p_command UUID,
    p_scope TEXT, p_album UUID, p_media_ids UUID[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_media_export_request(p_session_hash TEXT, p_command UUID,
    p_scope TEXT, p_album UUID, p_media_ids UUID[], p_variant_choices JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.create_media_export_request(p_session_hash TEXT, p_command UUID,
    p_scope TEXT, p_album UUID, p_media_ids UUID[], p_variant_choices JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.fail_media_export_job(p_job UUID, p_lease UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.fail_media_export_job(p_job UUID, p_lease UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.fail_media_export_library_part(p_job UUID, p_lease UUID,
    p_object UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.fail_media_export_library_part(p_job UUID, p_lease UUID, p_object
    UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.finalize_media_upload(p_session_hash TEXT, p_upload UUID,
    p_verified_mime TEXT, p_verified_size BIGINT, p_verified_sha TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.finalize_media_variant(p_session_hash TEXT, p_command UUID,
    p_variant UUID, p_byte_size BIGINT, p_sha256 TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.find_media_duplicates(p_session_hash TEXT, p_sha256 TEXT,
    p_byte_size BIGINT, p_after UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.finish_expired_media_export_artifact_cleanup(p_job UUID, p_part
    INTEGER, p_token UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.finish_expired_media_export_artifact_cleanup(p_job UUID, p_part
    INTEGER, p_token UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.finish_media_export_orphan_cleanup(p_job UUID, p_object UUID,
    p_token UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.finish_media_export_orphan_cleanup(p_job UUID, p_object UUID,
    p_token UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.guard_binary_object_identity()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_album_choices(p_session_hash TEXT, p_after UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_album_choices(p_session_hash TEXT, p_after UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_album_library(p_session_hash TEXT, p_scope TEXT, p_search
    TEXT, p_sort TEXT, p_after_key TEXT, p_after_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_albums(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_albums(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_editable_album_choices(p_session_hash TEXT, p_after UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_favorite_media_page(p_session_hash TEXT, p_before_time
    TIMESTAMP WITH TIME ZONE, p_before_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_media(p_session_hash TEXT, p_limit INTEGER)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_media_export_progress(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_media_export_progress(p_session_hash TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_media_export_requests(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_media_export_snapshot_page(p_job UUID, p_lease UUID,
    p_after BIGINT, p_limit INTEGER) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_media_export_snapshot_page(p_job UUID, p_lease UUID, p_after
    BIGINT, p_limit INTEGER) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_media_export_variant_choices(p_session_hash TEXT,
    p_media_ids UUID[]) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_media_export_variant_choices(p_session_hash TEXT,
    p_media_ids UUID[]) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_media_page(p_session_hash TEXT, p_before_time TIMESTAMP
    WITH TIME ZONE, p_before_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_media_picker_variants(p_session_hash TEXT, p_media_ids UUID
    []) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_media_picker_variants(p_session_hash TEXT, p_media_ids UUID[])
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_media_uploaders(p_session_hash TEXT, p_after UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_media_variants(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_pending_media_uploads(p_session_hash TEXT, p_after UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.lock_album_edit(p_session_hash TEXT, p_album UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.lock_media_edit(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.media_actor_can_export(p_actor UUID, p_media UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.media_actor_can_read(p_actor UUID, p_media_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.media_can_download_original(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.media_can_download_original(p_session_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.media_dependency_summary(p_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.media_dependency_summary(p_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.media_effective_grants(p_actor UUID, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.media_gallery_page(p_session_hash TEXT, p_query TEXT, p_tag TEXT,
    p_favorites BOOLEAN, p_type TEXT, p_uploader UUID, p_memory_from DATE, p_memory_to DATE,
    p_uploaded_from DATE, p_uploaded_to DATE, p_timezone TEXT, p_capture_from DATE, p_capture_to
    DATE, p_album UUID, p_sort TEXT, p_before_missing BOOLEAN, p_before_sort TEXT, p_before_created
    TIMESTAMP WITH TIME ZONE, p_before_id UUID, p_shared BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.media_gallery_page(p_session_hash TEXT, p_query TEXT, p_tag TEXT,
    p_favorites BOOLEAN, p_type TEXT, p_uploader UUID, p_memory_from DATE, p_memory_to DATE,
    p_uploaded_from DATE, p_uploaded_to DATE, p_timezone TEXT, p_capture_from DATE, p_capture_to
    DATE, p_album UUID, p_sort TEXT, p_before_missing BOOLEAN, p_before_sort TEXT, p_before_created
    TIMESTAMP WITH TIME ZONE, p_before_id UUID, p_shared BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.media_metadata_edit_context(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.media_metadata_edit_context(p_session_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.media_sharing_version(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.media_sharing_version(p_session_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.media_storage_dashboard(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.persist_upload_original_name()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.queue_media_export_orphan_cleanup(p_job UUID, p_object UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.queue_media_export_orphan_cleanup(p_job UUID, p_object UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_album_cover(p_session_hash TEXT, p_album UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_album_detail(p_session_hash TEXT, p_album UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_media_detail(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_media_detail(p_session_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_media_export_artifact(p_session_hash TEXT, p_job UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_media_export_artifact(p_session_hash TEXT, p_job UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_media_export_artifact_part(p_session_hash TEXT, p_job UUID,
    p_part INTEGER) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_media_export_artifact_part(p_session_hash TEXT, p_job UUID,
    p_part INTEGER) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_media_favorite(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_media_favorite(p_session_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_media_memory_date(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_media_memory_date(p_session_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_media_original_name(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_media_original_name(p_session_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_media_preview_source(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_media_tags(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_media_tags(p_session_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_media_upload(p_session_hash TEXT, p_upload UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_media_upload_decision(p_session_hash TEXT, p_upload UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_media_upload_resolution(p_session_hash TEXT, p_upload UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_media_upload_state(p_session_hash TEXT, p_upload UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_media_usage_links(p_session_hash TEXT, p_media_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_media_video_source(p_session_hash TEXT, p_media UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_media_video_source(p_session_hash TEXT, p_media UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.record_media_capture_metadata(p_session_hash TEXT, p_upload UUID,
    p_local_at TIMESTAMP WITHOUT TIME ZONE, p_offset_minutes SMALLINT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.record_media_export_progress(p_job UUID, p_lease UUID,
    p_exported BIGINT, p_skipped BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.record_media_export_progress(p_job UUID, p_lease UUID, p_exported
    BIGINT, p_skipped BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_album(p_session_hash TEXT, p_command UUID, p_title TEXT,
    p_description TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.register_media(p_session_hash TEXT, p_command UUID, p_title TEXT,
    p_mime_type TEXT, p_bucket TEXT, p_object_key UUID, p_byte_size BIGINT, p_sha256 TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_media(p_session_hash TEXT, p_command UUID, p_title TEXT,
    p_mime_type TEXT, p_bucket TEXT, p_object_key UUID, p_byte_size BIGINT, p_sha256 TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_media_usage_link(p_session_hash TEXT, p_command_id UUID,
    p_media_id UUID, p_variant_id UUID, p_consumer_module TEXT, p_consumer_resource_id UUID,
    p_placement_id UUID, p_usage_type TEXT, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.release_expired_media_export_artifact_cleanup(p_job UUID, p_part
    INTEGER, p_token UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.release_expired_media_export_artifact_cleanup(p_job UUID, p_part
    INTEGER, p_token UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.release_media_export_orphan_cleanup(p_job UUID, p_object UUID,
    p_token UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.release_media_export_orphan_cleanup(p_job UUID, p_object UUID,
    p_token UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.remove_media_from_album(p_session_hash TEXT, p_command UUID,
    p_album_id UUID, p_media_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.reorder_album_media(p_session_hash TEXT, p_command UUID, p_album
    UUID, p_version BIGINT, p_media_ids UUID[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.reserve_media_export_upload(p_job UUID, p_lease UUID, p_object
    UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.reserve_media_export_upload(p_job UUID, p_lease UUID, p_object
    UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.resolve_media_export_source(p_job UUID, p_lease UUID, p_media
    UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.resolve_media_export_source(p_job UUID, p_lease UUID, p_media
    UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.resolve_media_original_download(p_session_hash TEXT, p_media
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.resolve_media_variant(p_session_hash TEXT, p_variant UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.resolve_readable_binary(p_session_hash TEXT, p_binary UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.reuse_media_upload(p_session_hash TEXT, p_upload UUID, p_media
    UUID, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.revoke_media_usage_link(p_session_hash TEXT, p_command_id UUID,
    p_usage_id UUID, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.revoke_media_usage_link_by_consumer(p_session_hash TEXT,
    p_command_id UUID, p_usage_id UUID, p_consumer_module TEXT, p_consumer_resource_id UUID,
    p_placement_id UUID, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.revoke_media_usage_link_by_consumer(p_session_hash TEXT,
    p_command_id UUID, p_usage_id UUID, p_consumer_module TEXT, p_consumer_resource_id UUID,
    p_placement_id UUID, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.search_media_album_page(p_session_hash TEXT, p_query TEXT, p_tag
    TEXT, p_favorites BOOLEAN, p_type TEXT, p_uploader UUID, p_memory_from DATE, p_memory_to DATE,
    p_uploaded_from DATE, p_uploaded_to DATE, p_timezone TEXT, p_album UUID, p_before_time TIMESTAMP
    WITH TIME ZONE, p_before_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.search_media_capture_page(p_session_hash TEXT, p_query TEXT,
    p_tag TEXT, p_favorites BOOLEAN, p_type TEXT, p_uploader UUID, p_memory_from DATE, p_memory_to
    DATE, p_uploaded_from DATE, p_uploaded_to DATE, p_timezone TEXT, p_capture_from DATE,
    p_capture_to DATE, p_album UUID, p_before_time TIMESTAMP WITH TIME ZONE, p_before_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.search_media_memory_page(p_session_hash TEXT, p_query TEXT,
    p_tag TEXT, p_favorites BOOLEAN, p_type TEXT, p_uploader UUID, p_memory_from DATE, p_memory_to
    DATE, p_before_time TIMESTAMP WITH TIME ZONE, p_before_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.search_media_page(p_session_hash TEXT, p_query TEXT, p_tag TEXT,
    p_favorites BOOLEAN, p_before_time TIMESTAMP WITH TIME ZONE, p_before_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.search_media_timeline_page(p_session_hash TEXT, p_query TEXT,
    p_tag TEXT, p_favorites BOOLEAN, p_type TEXT, p_uploader UUID, p_memory_from DATE, p_memory_to
    DATE, p_uploaded_from DATE, p_uploaded_to DATE, p_timezone TEXT, p_capture_from DATE,
    p_capture_to DATE, p_album UUID, p_sort TEXT, p_before_missing BOOLEAN, p_before_sort TIMESTAMP
    WITHOUT TIME ZONE, p_before_created TIMESTAMP WITH TIME ZONE, p_before_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.search_media_timeline_page(p_session_hash TEXT, p_query TEXT,
    p_tag TEXT, p_favorites BOOLEAN, p_type TEXT, p_uploader UUID, p_memory_from DATE, p_memory_to
    DATE, p_uploaded_from DATE, p_uploaded_to DATE, p_timezone TEXT, p_capture_from DATE,
    p_capture_to DATE, p_album UUID, p_sort TEXT, p_before_missing BOOLEAN, p_before_sort TIMESTAMP
    WITHOUT TIME ZONE, p_before_created TIMESTAMP WITH TIME ZONE, p_before_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.search_media_type_page(p_session_hash TEXT, p_query TEXT, p_tag
    TEXT, p_favorites BOOLEAN, p_type TEXT, p_before_time TIMESTAMP WITH TIME ZONE, p_before_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.search_media_uploaded_page(p_session_hash TEXT, p_query TEXT,
    p_tag TEXT, p_favorites BOOLEAN, p_type TEXT, p_uploader UUID, p_memory_from DATE, p_memory_to
    DATE, p_uploaded_from DATE, p_uploaded_to DATE, p_timezone TEXT, p_before_time TIMESTAMP WITH
    TIME ZONE, p_before_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.search_media_uploader_page(p_session_hash TEXT, p_query TEXT,
    p_tag TEXT, p_favorites BOOLEAN, p_type TEXT, p_uploader UUID, p_before_time TIMESTAMP WITH TIME
    ZONE, p_before_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_album_cover(p_session_hash TEXT, p_command UUID, p_album
    UUID, p_version BIGINT, p_media UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_media_favorite(p_session_hash TEXT, p_command UUID, p_media
    UUID, p_version BIGINT, p_favorited BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.share_media(p_session_hash TEXT, p_command UUID, p_media_id UUID,
    p_grantee_id UUID, p_space_id UUID, p_mode TEXT, p_version BIGINT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.share_media(p_session_hash TEXT, p_command UUID, p_media_id UUID,
    p_grantee_id UUID, p_space_id UUID, p_mode TEXT, p_version BIGINT, p_confirmed BOOLEAN,
    p_can_download BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.trash_album(p_session_hash TEXT, p_command UUID, p_album UUID,
    p_version BIGINT, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.trash_media(p_session_hash TEXT, p_command UUID, p_media UUID,
    p_version BIGINT, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_album_metadata(p_session_hash TEXT, p_command UUID,
    p_album UUID, p_version BIGINT, p_title TEXT, p_description TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_media_memory_date(p_session_hash TEXT, p_command UUID,
    p_media UUID, p_space UUID, p_version BIGINT, p_memory_date DATE)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_media_metadata(p_session_hash TEXT, p_command UUID,
    p_media UUID, p_space UUID, p_version BIGINT, p_title TEXT, p_description TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_media_tags(p_session_hash TEXT, p_command UUID, p_media
    UUID, p_space UUID, p_version BIGINT, p_tags TEXT[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.validate_media_edit_recipe(p_recipe JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION media_library.assign_album_media_position()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION media_library.guard_album_version() FROM PUBLIC;

REVOKE ALL ON FUNCTION media_library.guard_media_version() FROM PUBLIC;
