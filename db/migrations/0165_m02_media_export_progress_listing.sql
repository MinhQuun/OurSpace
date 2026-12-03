CREATE FUNCTION app_internal.list_media_export_progress(p_session_hash text)
RETURNS TABLE(
  id uuid,
  scope text,
  status text,
  item_count integer,
  exported_count integer,
  skipped_count integer,
  created_at timestamptz,
  completed_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT j.id,j.scope,j.status,j.item_count,j.exported_count,j.skipped_count,
         j.created_at,j.completed_at
  FROM m02.media_export_jobs j
  WHERE j.actor_id=app_internal.session_actor(p_session_hash)
  ORDER BY j.created_at DESC,j.id DESC
  LIMIT 50;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_media_export_progress(text) FROM PUBLIC;
