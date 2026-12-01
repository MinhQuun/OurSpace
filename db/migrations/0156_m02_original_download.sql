ALTER TABLE app_internal.pairing_request_policies
  DROP CONSTRAINT pairing_request_policies_action_check;
ALTER TABLE app_internal.pairing_request_policies
  ADD CONSTRAINT pairing_request_policies_action_check
  CHECK(action IN (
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
    'media_variant_list','media_variant_read','media_variant_source_dimensions','media_original_download'
  ));

CREATE FUNCTION app_internal.media_can_download_original(p_session_hash text,p_media uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM m10.resources r
    JOIN m02.media m ON m.id=r.id
    JOIN app_internal.binary_objects b ON b.resource_id=r.id AND b.purpose='original'
    WHERE r.id=p_media AND r.module='M02' AND r.kind='media'
      AND r.owner_id=app_internal.session_actor(p_session_hash)
      AND app_internal.can_read_resource(p_session_hash,r.id)
  );
$function$;
REVOKE ALL ON FUNCTION app_internal.media_can_download_original(text,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.resolve_media_original_download(p_session_hash text,p_media uuid)
RETURNS TABLE(binary_id uuid,original_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $function$
  SELECT b.id,app_internal.read_media_original_name(p_session_hash,p_media)
  FROM m10.resources r
  JOIN m02.media m ON m.id=r.id
  JOIN app_internal.binary_objects b ON b.resource_id=r.id AND b.purpose='original'
  WHERE r.id=p_media AND r.module='M02' AND r.kind='media'
    AND r.owner_id=app_internal.session_actor(p_session_hash)
    AND app_internal.can_read_resource(p_session_hash,r.id)
  ORDER BY b.created_at DESC,b.id DESC
  LIMIT 1;
$function$;
REVOKE ALL ON FUNCTION app_internal.resolve_media_original_download(text,uuid) FROM PUBLIC;

INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('media_original_download',20,60)
ON CONFLICT (action) DO NOTHING;
