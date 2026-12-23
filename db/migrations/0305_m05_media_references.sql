-- M05 stores references through M02's media_usage_links and rechecks both ACLs.
CREATE FUNCTION app_internal.list_calendar_event_media(
  p_session_hash text,
  p_event_id uuid
)
RETURNS TABLE(
  usage_id uuid,
  media_id uuid,
  variant_id uuid,
  title text,
  mime_type text,
  created_at timestamptz,
  can_unlink boolean
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT u.id,u.media_id,u.variant_id,m.title,m.mime_type,u.created_at,
    (r.owner_id=app_internal.session_actor(p_session_hash) OR u.created_by=app_internal.session_actor(p_session_hash))
  FROM media_library.media_usage_links u
  JOIN media_library.media m ON m.id=u.media_id
  JOIN account_platform.resources r ON r.id=m.id
  JOIN account_platform.resources event_resource ON event_resource.id=u.consumer_resource_id
  LEFT JOIN media_library.media_variants v ON v.id=u.variant_id AND v.media_id=u.media_id
  WHERE u.consumer_module='M05' AND u.consumer_resource_id=p_event_id
    AND u.usage_type='event' AND u.revoked_at IS NULL
    AND r.module='M02' AND r.kind='media' AND r.deleted_at IS NULL AND r.access_mode='standard'
    AND event_resource.module='M05' AND event_resource.kind='event' AND event_resource.deleted_at IS NULL
    AND (u.variant_id IS NULL OR v.state='ready')
    AND app_internal.can_read_resource(p_session_hash,p_event_id)
    AND app_internal.can_read_resource(p_session_hash,u.media_id)
    AND app_internal.can_read_media_usage_consumer(p_session_hash,'M05',p_event_id)
  ORDER BY u.created_at,u.id
$fn$;

REVOKE ALL ON FUNCTION app_internal.list_calendar_event_media(text,uuid) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.list_calendar_event_media(text,uuid) TO ourspace_runtime;
  END IF;
END
$runtime$;
