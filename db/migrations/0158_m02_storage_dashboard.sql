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
    'media_storage_dashboard'
  ));

CREATE FUNCTION app_internal.media_storage_dashboard(p_session_hash text)
RETURNS TABLE(
  photo_count bigint,
  video_count bigint,
  logical_asset_count bigint,
  trash_asset_count bigint,
  original_bytes numeric,
  preview_variant_bytes numeric,
  trash_bytes numeric,
  total_bytes numeric,
  recent_uploads jsonb
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $function$
  WITH actor AS (
    SELECT app_internal.session_actor(p_session_hash) AS account_id
  ), owned AS (
    SELECT m.id,m.title,m.mime_type,m.created_at,r.deleted_at
    FROM actor a
    JOIN m10.resources r ON r.owner_id=a.account_id
      AND r.module='M02' AND r.kind='media'
    JOIN m02.media m ON m.id=r.id
  ), stored AS (
    SELECT b.byte_size::numeric AS byte_size,r.deleted_at,b.purpose
    FROM actor a
    JOIN m10.resources r ON r.owner_id=a.account_id
      AND r.module='M02' AND r.kind='media'
    JOIN app_internal.binary_objects b ON b.resource_id=r.id
      AND b.purpose IN ('original','preview')
    UNION ALL
    SELECT v.byte_size::numeric,r.deleted_at,'variant'::text
    FROM actor a
    JOIN m10.resources r ON r.owner_id=a.account_id
      AND r.module='M02' AND r.kind='media'
    JOIN m02.media_variants v ON v.media_id=r.id AND v.state='ready'
    WHERE v.byte_size IS NOT NULL
  )
  SELECT
    (SELECT count(*)::bigint FROM owned m
      WHERE m.deleted_at IS NULL AND m.mime_type LIKE 'image/%'),
    (SELECT count(*)::bigint FROM owned m
      WHERE m.deleted_at IS NULL AND m.mime_type LIKE 'video/%'),
    (SELECT count(*)::bigint FROM owned m WHERE m.deleted_at IS NULL),
    (SELECT count(*)::bigint FROM owned m WHERE m.deleted_at IS NOT NULL),
    COALESCE((SELECT sum(s.byte_size) FROM stored s WHERE s.purpose='original'),0)::numeric,
    COALESCE((SELECT sum(s.byte_size) FROM stored s WHERE s.purpose IN ('preview','variant')),0)::numeric,
    COALESCE((SELECT sum(s.byte_size) FROM stored s WHERE s.deleted_at IS NOT NULL),0)::numeric,
    COALESCE((SELECT sum(s.byte_size) FROM stored s),0)::numeric,
    COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id',recent.id,'title',recent.title,'mimeType',recent.mime_type,'createdAt',recent.created_at
      ) ORDER BY recent.created_at DESC,recent.id DESC)
      FROM (
        SELECT m.id,m.title,m.mime_type,m.created_at
        FROM owned m WHERE m.deleted_at IS NULL
        ORDER BY m.created_at DESC,m.id DESC LIMIT 5
      ) recent
    ),'[]'::jsonb)
  FROM actor a
  WHERE a.account_id IS NOT NULL;
$function$;
REVOKE ALL ON FUNCTION app_internal.media_storage_dashboard(text) FROM PUBLIC;

INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('media_storage_dashboard',60,60)
ON CONFLICT (action) DO NOTHING;
