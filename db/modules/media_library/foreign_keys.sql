-- Media Library / Foreign Keys

ALTER TABLE ONLY media_library.album_items
    ADD CONSTRAINT album_items_album_id_fkey FOREIGN KEY (album_id)
        REFERENCES account_platform.resources(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.album_items
    ADD CONSTRAINT album_items_media_id_fkey FOREIGN KEY (media_id)
        REFERENCES account_platform.resources(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.album_media_order_sequences
    ADD CONSTRAINT album_media_order_sequences_album_id_fkey FOREIGN KEY (album_id)
        REFERENCES media_library.albums(id) ON DELETE CASCADE;

ALTER TABLE ONLY media_library.albums
    ADD CONSTRAINT albums_cover_media_id_fkey FOREIGN KEY (cover_media_id)
        REFERENCES media_library.media(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.albums
    ADD CONSTRAINT albums_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.albums
    ADD CONSTRAINT albums_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id) ON
        DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_copy_sources
    ADD CONSTRAINT media_copy_sources_binary_id_fkey FOREIGN KEY (binary_id)
        REFERENCES app_internal.binary_objects(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_copy_sources
    ADD CONSTRAINT media_copy_sources_copy_id_fkey FOREIGN KEY (copy_id)
        REFERENCES media_library.media(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_copy_sources
    ADD CONSTRAINT media_copy_sources_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_copy_sources
    ADD CONSTRAINT media_copy_sources_source_media_id_fkey FOREIGN KEY (source_media_id)
        REFERENCES media_library.media(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_export_artifacts
    ADD CONSTRAINT media_export_artifacts_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES media_library.media_export_jobs(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_export_items
    ADD CONSTRAINT media_export_items_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES media_library.media_export_jobs(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_export_items
    ADD CONSTRAINT media_export_items_media_id_fkey FOREIGN KEY (media_id)
        REFERENCES media_library.media(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_export_jobs
    ADD CONSTRAINT media_export_jobs_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_export_jobs
    ADD CONSTRAINT media_export_jobs_album_id_fkey FOREIGN KEY (album_id)
        REFERENCES media_library.albums(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_export_orphan_cleanup
    ADD CONSTRAINT media_export_orphan_cleanup_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES media_library.media_export_jobs(id) ON DELETE CASCADE;

ALTER TABLE ONLY media_library.media_export_part_checkpoints
    ADD CONSTRAINT media_export_part_checkpoints_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES media_library.media_export_jobs(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_favorites
    ADD CONSTRAINT media_favorites_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_favorites
    ADD CONSTRAINT media_favorites_media_id_fkey FOREIGN KEY (media_id)
        REFERENCES media_library.media(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media
    ADD CONSTRAINT media_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id) ON
        DELETE RESTRICT;

ALTER TABLE ONLY media_library.media
    ADD CONSTRAINT media_memory_date_set_by_fkey FOREIGN KEY (memory_date_set_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_tags
    ADD CONSTRAINT media_tags_media_id_fkey FOREIGN KEY (media_id)
        REFERENCES media_library.media(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_tags
    ADD CONSTRAINT media_tags_tag_id_fkey FOREIGN KEY (tag_id) REFERENCES media_library.tags(id) ON
        DELETE RESTRICT;

ALTER TABLE ONLY media_library.media
    ADD CONSTRAINT media_uploaded_by_fkey FOREIGN KEY (uploaded_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_usage_links
    ADD CONSTRAINT media_usage_links_consumer_resource_id_fkey FOREIGN KEY (consumer_resource_id)
        REFERENCES account_platform.resources(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_usage_links
    ADD CONSTRAINT media_usage_links_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_usage_links
    ADD CONSTRAINT media_usage_links_media_id_fkey FOREIGN KEY (media_id)
        REFERENCES media_library.media(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_usage_links
    ADD CONSTRAINT media_usage_links_revoked_by_fkey FOREIGN KEY (revoked_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_usage_links
    ADD CONSTRAINT media_usage_links_variant_id_fkey FOREIGN KEY (variant_id)
        REFERENCES media_library.media_variants(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_variants
    ADD CONSTRAINT media_variants_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_variants
    ADD CONSTRAINT media_variants_media_id_fkey FOREIGN KEY (media_id)
        REFERENCES media_library.media(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_variants
    ADD CONSTRAINT media_variants_source_binary_id_fkey FOREIGN KEY (source_binary_id)
        REFERENCES app_internal.binary_objects(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.media_variants
    ADD CONSTRAINT media_variants_source_variant_id_fkey FOREIGN KEY (source_variant_id)
        REFERENCES media_library.media_variants(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.tags
    ADD CONSTRAINT tags_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES account_platform.accounts(id)
        ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.upload_items
    ADD CONSTRAINT upload_items_media_id_fkey FOREIGN KEY (media_id)
        REFERENCES media_library.media(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.upload_items
    ADD CONSTRAINT upload_items_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY media_library.upload_separate_decisions
    ADD CONSTRAINT upload_separate_decisions_upload_id_fkey FOREIGN KEY (upload_id)
        REFERENCES media_library.upload_items(id) ON DELETE RESTRICT;
