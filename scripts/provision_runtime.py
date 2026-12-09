"""Provision a local server login without granting application data access."""
import re
import secrets

from local_db import ROOT, sql


def provision(database='ourspace'):
    if not re.fullmatch(r'ourspace(?:_[a-z0-9]+)*', database):
        raise ValueError('Invalid local database name')
    path = ROOT / '.local/runtime-db-password'
    path.parent.mkdir(exist_ok=True)
    if not path.exists():
        with path.open('x', encoding='utf-8') as handle:
            handle.write(secrets.token_urlsafe(48))
    password = path.read_text(encoding='utf-8').strip()
    if not re.fullmatch(r'[A-Za-z0-9_-]{40,}', password):
        raise ValueError('Invalid local runtime credential format')
    sql("""DO $$ BEGIN
IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
CREATE ROLE ourspace_runtime LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS;
END IF;
END $$;""")
    # Secret is passed on stdin, never printed or included in process arguments.
    sql(f"ALTER ROLE ourspace_runtime PASSWORD '{password}';")
    sql(f'GRANT CONNECT ON DATABASE {database} TO ourspace_runtime;')
    sql('''GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.session_actor(text),
    app_internal.revoke_session(text, uuid),
    app_internal.issue_verified_session(text,text,uuid,text),
    app_internal.list_sessions(text), app_internal.revoke_other_sessions(text),
    app_internal.authenticate_session(text),
    app_internal.begin_mfa_enrollment(text,text,uuid),
    app_internal.record_mfa_factor(text,text,uuid,bigint,uuid,boolean),
    app_internal.record_mfa_recovery(text,text,uuid,bigint,text,boolean),
    app_internal.bound_mfa_factor(text,uuid),
    app_internal.replace_mfa_recovery_receipt(text,text,uuid,bigint,text),
    app_internal.cancel_pending_mfa(text,text,uuid,bigint),
    app_internal.authorize_mfa_removal(text,text,uuid,bigint,text),
    app_internal.finish_mfa_removal(text,uuid,text),
    app_internal.pending_mfa_removal(text,uuid,text),
    app_internal.consume_password_recovery(text),
    app_internal.invalidate_credential_sessions(text,uuid),
    app_internal.begin_credential_change(text,uuid,text),
    app_internal.finish_credential_change(text,uuid,text),
    app_internal.pending_credential_change(text,uuid,text),
    app_internal.create_pairing_invitation(text,uuid,text),
    app_internal.decide_pairing_invitation(text,uuid,uuid,text,text),
    app_internal.confirm_pairing(text,uuid,uuid,uuid,bigint,boolean),
    app_internal.inspect_pairing_invitation(text,uuid,text),
    app_internal.list_pairing_invitations(text),
    app_internal.consume_pairing_request(text,text),
    app_internal.disconnect_space(text,text,uuid,uuid,bigint,boolean),
    app_internal.list_my_spaces(text),
    app_internal.inspect_resource_access(text,uuid),
    app_internal.list_owned_resource_grants(text,uuid),
    app_internal.resource_sharing_options(text,uuid),
    app_internal.resolve_readable_binary(text,uuid),
    app_internal.read_my_profile(text),
    app_internal.read_personal_preferences(text),
    app_internal.update_personal_preferences(text,uuid,bigint,text,text,text,text,text,text,numeric),
    app_internal.read_couple_profile(text,uuid),
    app_internal.read_couple_profile_history(text,uuid,bigint),
    app_internal.update_couple_profile(text,uuid,uuid,bigint,text,text),
    app_internal.read_partner_profile(text,uuid),
    app_internal.list_my_profile_field_grants(text),
    app_internal.issue_profile_field_grant(text,uuid,uuid,uuid,uuid,text,bigint,boolean),
    app_internal.revoke_profile_field_grant(text,uuid,uuid,uuid,bigint,boolean),
    app_internal.issue_resource_grant(text,uuid,uuid,uuid,uuid,text,bigint,boolean),
    app_internal.revoke_resource_grant(text,uuid,uuid,uuid,bigint,boolean),
    app_internal.current_mfa_enrollment(text),
    app_internal.read_notifications(text,integer,boolean),
    app_internal.unread_notification_count(text),
    app_internal.mark_notification_read(text,uuid),
    app_internal.mark_all_notifications_read(text),
    app_internal.hide_notification(text,uuid),
    app_internal.read_notification_preferences(text),
    app_internal.update_notification_preferences(text,uuid,bigint,boolean,boolean,integer,integer,jsonb),
    app_internal.list_trashed_items(text),
    app_internal.restore_trashed_item(text,uuid,uuid),
    app_internal.purge_trashed_item(text,uuid,uuid),
    app_internal.purge_expired_trashed_items(text),
    app_internal.create_account_export_artifact(text,uuid),
app_internal.read_account_export_artifact(text,uuid),
app_internal.share_media(text,uuid,uuid,uuid,uuid,text,bigint,boolean),
app_internal.share_media(text,uuid,uuid,uuid,uuid,text,bigint,boolean,boolean),
app_internal.begin_media_upload(text,uuid,text,text,bigint,text),
app_internal.begin_media_upload_with_name(text,uuid,text,text,text,bigint,text),
app_internal.read_media_upload(text,uuid),
app_internal.read_media_upload_state(text,uuid),
app_internal.read_media_upload_resolution(text,uuid),
app_internal.read_media_upload_decision(text,uuid),
app_internal.keep_upload_separate(text,uuid,boolean),
app_internal.reuse_media_upload(text,uuid,uuid,boolean),
app_internal.cancel_media_upload(text,uuid),
app_internal.list_pending_media_uploads(text,uuid),
app_internal.find_media_duplicates(text,text,bigint,uuid),
app_internal.register_album(text,uuid,text,text),
app_internal.list_albums(text),
app_internal.register_photobook(text,uuid,text,text,text),
app_internal.list_photobooks(text),
app_internal.list_photobook_library(text),
app_internal.list_owned_photobook_publications(text,uuid,bigint),
app_internal.read_photobook(text,uuid),
app_internal.create_diary_entry(text,uuid,date,text,text),
app_internal.create_diary_photobook_snapshot(text,uuid,uuid,bigint,uuid,uuid,bigint,uuid[],boolean),
app_internal.list_diary_entries(text),
app_internal.read_diary_entry(text,uuid),
app_internal.update_diary_entry(text,uuid,uuid,bigint,date,text,text),
app_internal.publish_diary_entry(text,uuid,uuid,bigint),
app_internal.attach_diary_media(text,uuid,uuid,bigint,uuid,uuid),
app_internal.unlink_diary_media(text,uuid,uuid,bigint,uuid),
app_internal.read_diary_media_usage_links(text,uuid),
    app_internal.publish_photobook(text,uuid,uuid,bigint,boolean),
    app_internal.set_photobook_publish_grant(text,uuid,uuid,uuid,boolean,bigint,boolean),
    app_internal.edit_photobook_page_text(text,uuid,uuid,uuid,bigint,uuid,text,text,boolean),
    app_internal.edit_photobook_canvas_typography(text,uuid,uuid,uuid,bigint,uuid,text,integer,text,text,boolean),
    app_internal.set_photobook_page_image_crop(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean),
    app_internal.add_photobook_canvas_shape(text,uuid,uuid,uuid,bigint,uuid,text,text,text,integer,double precision,boolean),
    app_internal.set_photobook_canvas_shape_style(text,uuid,uuid,uuid,bigint,uuid,text,text,integer,double precision,boolean,text),
    app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean,text),
    app_internal.delete_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean),
    app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean),
    app_internal.set_photobook_page_access_mode(text,uuid,uuid,uuid,bigint,text,boolean),
    app_internal.photobook_page_manager_state(text,uuid),
    app_internal.create_photobook_page(text,uuid,uuid,bigint,uuid,bigint),
    app_internal.create_photobook_page_from_template(text,uuid,uuid,bigint,text,jsonb),
    app_internal.reorder_photobook_pages(text,uuid,uuid,bigint,jsonb),
    app_internal.delete_photobook_page(text,uuid,uuid,uuid,bigint,bigint,boolean),
    app_internal.restore_photobook_page(text,uuid,uuid,uuid,bigint,bigint,boolean),
    app_internal.photobook_collaboration_access(text,uuid,uuid),
    app_internal.issue_photobook_collaboration_ticket(text,uuid,uuid,text),
    app_internal.resolve_photobook_collaboration_ticket(text,uuid,uuid),
    app_internal.read_photobook_collaboration_document(text,uuid,uuid),
    app_internal.apply_photobook_collaboration_update(text,uuid,uuid,text,bytea,text,text),
    app_internal.read_photobook_collaboration_updates(text,uuid,uuid),
    app_internal.store_photobook_collaboration_update(text,uuid,uuid,text,bytea),
    app_internal.can_read_photobook_page(text,uuid,uuid),
app_internal.list_album_choices(text,uuid),
app_internal.list_album_library(text,text,text,text,text,uuid),
app_internal.list_editable_album_choices(text,uuid),
app_internal.update_album_metadata(text,uuid,uuid,bigint,text,text),
app_internal.read_album_detail(text,uuid),
app_internal.read_album_cover(text,uuid),
app_internal.set_album_cover(text,uuid,uuid,bigint,uuid),
app_internal.reorder_album_media(text,uuid,uuid,bigint,uuid[]),
app_internal.trash_album(text,uuid,uuid,bigint,boolean),
app_internal.trash_media(text,uuid,uuid,bigint,boolean),
app_internal.album_can_trash(text,uuid),
app_internal.add_media_to_album(text,uuid,uuid,uuid),
app_internal.add_media_to_album_decision(text,uuid,uuid,uuid,text,bigint,boolean),
app_internal.add_media_to_album_decision(text,uuid,uuid,uuid,text,bigint,boolean,boolean),
app_internal.remove_media_from_album(text,uuid,uuid,uuid),
app_internal.list_media_page(text,timestamptz,uuid),
app_internal.list_favorite_media_page(text,timestamptz,uuid),
app_internal.search_media_page(text,text,text,boolean,timestamptz,uuid),
app_internal.search_media_type_page(text,text,text,boolean,text,timestamptz,uuid),
app_internal.search_media_uploader_page(text,text,text,boolean,text,uuid,timestamptz,uuid),
app_internal.list_media_uploaders(text,uuid),
app_internal.search_media_album_page(text,text,text,boolean,text,uuid,date,date,date,date,text,uuid,timestamptz,uuid),
app_internal.search_media_uploaded_page(text,text,text,boolean,text,uuid,date,date,date,date,text,timestamptz,uuid),
app_internal.search_media_capture_page(text,text,text,boolean,text,uuid,date,date,date,date,text,date,date,uuid,timestamptz,uuid),
app_internal.search_media_timeline_page(text,text,text,boolean,text,uuid,date,date,date,date,text,date,date,uuid,text,boolean,timestamp without time zone,timestamptz,uuid),
app_internal.search_media_memory_page(text,text,text,boolean,text,uuid,date,date,timestamptz,uuid),
app_internal.read_media_preview_source(text,uuid),
app_internal.read_media_video_source(text,uuid),
app_internal.begin_media_variant(text,uuid,uuid,bigint,uuid,jsonb),
app_internal.finalize_media_variant(text,uuid,uuid,bigint,text),
app_internal.list_media_variants(text,uuid),
app_internal.resolve_media_variant(text,uuid),
app_internal.read_media_detail(text,uuid),
app_internal.register_media(text,uuid,text,text,text,uuid,bigint,text),
app_internal.media_can_download_original(text,uuid),
app_internal.resolve_media_original_download(text,uuid),
app_internal.create_media_export_request(text,uuid,text,uuid,uuid[],jsonb),
app_internal.list_media_export_variant_choices(text,uuid[]),
app_internal.cancel_media_export_request(text,uuid),
app_internal.list_media_export_requests(text),
app_internal.list_media_export_progress(text),
app_internal.claim_media_export_job(integer),
app_internal.claim_expired_media_export_artifacts(integer),
app_internal.finish_expired_media_export_artifact_cleanup(uuid,integer,uuid),
app_internal.release_expired_media_export_artifact_cleanup(uuid,integer,uuid),
app_internal.claim_media_export_orphan_cleanup(integer),
app_internal.release_media_export_orphan_cleanup(uuid,uuid,uuid),
app_internal.finish_media_export_orphan_cleanup(uuid,uuid,uuid),
app_internal.resolve_media_export_source(uuid,uuid,uuid),
app_internal.list_media_export_snapshot_page(uuid,uuid,bigint,integer),
app_internal.complete_media_export_library_part(uuid,uuid,integer,uuid,bigint,text,uuid[],uuid[],bigint,timestamptz),
app_internal.record_media_export_progress(uuid,uuid,bigint,bigint),
app_internal.complete_media_export_job(uuid,uuid,uuid,bigint,text,uuid[],timestamptz),
app_internal.fail_media_export_job(uuid,uuid),
app_internal.fail_media_export_library_part(uuid,uuid,uuid),
app_internal.read_media_export_artifact(text,uuid),
app_internal.read_media_export_artifact_part(text,uuid,integer),
app_internal.can_remove_cancelled_media_export_artifact(uuid,uuid),
app_internal.queue_media_export_orphan_cleanup(uuid,uuid),
app_internal.media_storage_dashboard(text),
app_internal.list_media_picker_variants(text,uuid[]),
app_internal.read_media_original_name(text,uuid),
app_internal.media_sharing_version(text,uuid),
app_internal.read_media_memory_date(text,uuid),
app_internal.read_media_tags(text,uuid),
app_internal.update_media_tags(text,uuid,uuid,uuid,bigint,text[]),
app_internal.read_media_favorite(text,uuid),
app_internal.set_media_favorite(text,uuid,uuid,bigint,boolean),
app_internal.update_media_memory_date(text,uuid,uuid,uuid,bigint,date),
app_internal.media_metadata_edit_context(text,uuid),
app_internal.update_media_metadata(text,uuid,uuid,uuid,bigint,text,text),
app_internal.finalize_media_upload(text,uuid,text,bigint,text),
app_internal.record_media_capture_metadata(text,uuid,timestamp without time zone,smallint),
app_internal.list_export_jobs(text),
    app_internal.create_export_job(text,uuid,text),
    app_internal.list_backup_jobs(text),
    app_internal.create_backup_job(text,uuid,text),
    app_internal.list_restore_jobs(text),
    app_internal.create_restore_job(text,uuid,text,uuid) TO ourspace_runtime;''', database)
    # Support both deployed profile command signatures during the avatar migration.
    # Resolve only this fixed allowlist; never grant all schema functions.
    sql("""DO $$ DECLARE signature text; target regprocedure; BEGIN
      FOREACH signature IN ARRAY ARRAY[
        'app_internal.update_my_profile(text,uuid,bigint,text,text,date,text)',
        'app_internal.update_my_profile(text,uuid,bigint,text,text,date,text,uuid)'
      ] LOOP
        target := to_regprocedure(signature);
        IF target IS NOT NULL THEN
          EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO ourspace_runtime', target);
        END IF;
      END LOOP;
    END $$;""", database)
    # Local evaluation defaults only; production thresholds require separate review.
    # Independent action windows keep inspection spam from exhausting revocation.
    sql("""INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('create',10,60),('inspect',30,60),('list',60,60),
('accept',10,60),('reject',10,60),('revoke',20,60),('confirm',10,60),
('spaces_list',60,60),('disconnect',10,60),('permission_inspect',60,60),
('permission_list',60,60),('permission_grant',20,60),('permission_revoke',20,60),('binary_download',30,60),
('profile_read',60,60),('profile_update',20,60),
('profile_preferences',60,60),('profile_preferences_update',20,60),
('profile_couple',60,60),('profile_couple_history',60,60),('profile_couple_update',20,60),
('profile_partner',60,60),('profile_grants',60,60),('profile_share',20,60),('profile_revoke',20,60),
('notifications_list',60,60),('notifications_count',120,60),('notifications_read',60,60),('notifications_hide',60,60),('notifications_read_all',30,60),('notifications_preferences',60,60),('notifications_preferences_update',20,60),
('trash_list',60,60),('trash_restore',20,60),('trash_purge',20,60),('trash_purge_expired',30,60),
('export_account_create',10,60),('export_account_download',30,60),
('media_share',20,60),('media_album_create',20,60),('media_album_list',60,60),('media_album_add',30,60),('media_album_remove',30,60),('media_album_update',30,60),
('media_preview',120,60),('media_variant_save',20,60),('media_variant_list',120,60),('media_variant_read',60,60),('media_variant_source_dimensions',30,60),('media_original_download',20,60),('media_storage_dashboard',60,60),('media_picker_list',120,60),('media_album_export_metadata',60,60),('media_export_request',10,60),('media_export_list',60,60),('media_register',30,60),('media_list',120,60),('media_upload_reuse',30,60),('media_upload_cancel',30,60),('media_upload_begin',30,60),('media_upload_status',120,60),('media_upload_bytes',30,60),
('export_jobs_create',20,60),('export_jobs_list',60,60),
('backup_jobs_create',20,60),('backup_jobs_list',60,60),('restore_jobs_create',20,60),('restore_jobs_list',60,60)
ON CONFLICT(action) DO NOTHING;""", database)
    print('Local runtime login provisioned; explicit auth functions only, no table grants.')


if __name__ == '__main__':
    provision()
