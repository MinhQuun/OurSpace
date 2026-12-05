-- Keep the legacy authenticated media registration route available to the least-privilege runtime.
-- Fresh local runtimes receive the same narrow grant from scripts/provision_runtime.py.
DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.register_media(text,uuid,text,text,text,uuid,bigint,text)
      TO ourspace_runtime;
  END IF;
END;
$grant$;

ALTER TABLE app_internal.pairing_request_policies
  DROP CONSTRAINT pairing_request_policies_action_check;
ALTER TABLE app_internal.pairing_request_policies
  ADD CONSTRAINT pairing_request_policies_action_check
  CHECK (action IN (
    'list','create','inspect','accept','reject','revoke','confirm','spaces_list','disconnect',
    'permission_inspect','permission_list','permission_grant','permission_revoke','binary_download',
    'profile_read','profile_update','profile_partner','profile_grants','profile_share','profile_revoke',
    'profile_couple','profile_couple_history','profile_couple_update','profile_preferences',
    'profile_preferences_update','notifications_list','notifications_count','notifications_read',
    'notifications_hide','notifications_read_all','notifications_preferences',
    'notifications_preferences_update','trash_list','trash_restore','trash_purge','trash_purge_expired',
    'export_jobs_create','export_jobs_list','backup_jobs_create','backup_jobs_list','restore_jobs_create',
    'restore_jobs_list','export_account_create','export_account_download','media_share',
    'media_upload_begin','media_upload_status','media_upload_bytes','media_upload_cancel',
    'media_upload_reuse','media_list','media_preview','media_album_create','media_album_list',
    'media_album_add','media_album_remove','media_album_update','media_variant_save',
    'media_variant_list','media_variant_read','media_variant_source_dimensions',
    'media_original_download','media_storage_dashboard','media_picker_list',
    'media_album_export_metadata','media_export_request','media_export_list','media_register',
    'photobook_create','photobook_read','photobook_publish','photobook_edit'
  ));
INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('media_register',30,60)
ON CONFLICT (action) DO NOTHING;
