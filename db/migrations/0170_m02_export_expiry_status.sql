-- Keep the lifecycle visible after private artifact bytes expire. A missing
-- artifact row on a completed job is also presented as expired, never ready.
DROP FUNCTION app_internal.list_media_export_progress(text);

CREATE FUNCTION app_internal.list_media_export_progress(p_session_hash text)
RETURNS TABLE(
  id uuid,
  scope text,
  status text,
  item_count integer,
  exported_count integer,
  skipped_count integer,
  created_at timestamptz,
  completed_at timestamptz,
  expires_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT j.id,j.scope,
         CASE WHEN j.status='completed'
                    AND (f.expires_at IS NULL OR f.expires_at<=statement_timestamp())
              THEN 'expired' ELSE j.status END,
         j.item_count,j.exported_count,j.skipped_count,j.created_at,j.completed_at,f.expires_at
  FROM m02.media_export_jobs j
  LEFT JOIN m02.media_export_artifacts f ON f.job_id=j.id
  WHERE j.actor_id=app_internal.session_actor(p_session_hash)
  ORDER BY j.created_at DESC,j.id DESC
  LIMIT 50;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_media_export_progress(text) FROM PUBLIC;

DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.list_media_export_progress(text) TO ourspace_runtime;
  END IF;
END;
$grant$;
