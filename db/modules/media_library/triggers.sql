-- Media Library / Triggers

CREATE TRIGGER album_items_position_before_insert BEFORE INSERT ON media_library.album_items FOR
    EACH ROW EXECUTE FUNCTION media_library.assign_album_media_position();

CREATE TRIGGER album_version_trigger BEFORE UPDATE ON media_library.albums FOR EACH ROW EXECUTE
    FUNCTION media_library.guard_album_version();

CREATE TRIGGER commit_media_export_upload AFTER INSERT ON media_library.media_export_artifacts FOR
    EACH ROW EXECUTE FUNCTION app_internal.commit_media_export_upload();

CREATE TRIGGER copy_memory_date AFTER INSERT ON media_library.media_copy_sources FOR EACH ROW
    EXECUTE FUNCTION app_internal.copy_media_memory_date();

CREATE TRIGGER copy_tags AFTER INSERT ON media_library.media_copy_sources FOR EACH ROW EXECUTE
    FUNCTION app_internal.copy_media_tags();

CREATE TRIGGER immutable_copy_source BEFORE UPDATE ON media_library.media_copy_sources FOR EACH ROW
    EXECUTE FUNCTION app_internal.guard_binary_object_identity();

CREATE TRIGGER immutable_separate_decision BEFORE DELETE OR UPDATE ON media_library.upload_separate_decisions
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_binary_object_identity();

CREATE TRIGGER immutable_upload_intent BEFORE UPDATE ON media_library.upload_items FOR EACH ROW
    EXECUTE FUNCTION app_internal.guard_upload_intent();

CREATE TRIGGER media_version_trigger BEFORE UPDATE ON media_library.media FOR EACH ROW EXECUTE
    FUNCTION media_library.guard_media_version();

CREATE TRIGGER upload_original_name_finalized AFTER UPDATE OF media_id ON media_library.upload_items
    FOR EACH ROW EXECUTE FUNCTION app_internal.persist_upload_original_name();
