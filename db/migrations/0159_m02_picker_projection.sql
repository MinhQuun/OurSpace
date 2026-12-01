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
    'media_variant_list','media_variant_read','media_variant_source_dimensions','media_original_download',
    'media_storage_dashboard','media_picker_list'
  ));

CREATE FUNCTION app_internal.list_media_picker_variants(
  p_session_hash text,
  p_media_ids uuid[]
)
RETURNS TABLE(
  media_id uuid,
  variant_id uuid,
  source_variant_id uuid,
  mime_type text,
  byte_size bigint,
  created_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $function$
BEGIN
  IF p_media_ids IS NULL OR cardinality(p_media_ids)>50
     OR array_position(p_media_ids,NULL) IS NOT NULL THEN
    RAISE EXCEPTION 'invalid picker media ids' USING ERRCODE='22023';
  END IF;
  IF app_internal.session_actor(p_session_hash) IS NULL THEN RETURN; END IF;
  RETURN QUERY
    SELECT v.media_id,v.id,v.source_variant_id,v.mime_type,v.byte_size,v.created_at
    FROM m02.media_variants v
    JOIN app_internal.binary_objects b ON b.id=v.id AND b.purpose='variant'
    WHERE v.media_id=ANY(p_media_ids)
      AND v.state='ready'
      AND app_internal.can_read_resource(p_session_hash,v.media_id)
    ORDER BY v.media_id,v.created_at,v.id;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.list_media_picker_variants(text,uuid[]) FROM PUBLIC;

INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('media_picker_list',120,60)
ON CONFLICT (action) DO NOTHING;
