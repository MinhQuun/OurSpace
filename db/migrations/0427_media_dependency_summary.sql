-- Report only authorized dependency kinds, never a hidden title, identifier or count.
CREATE FUNCTION app_internal.media_dependency_summary(p_hash text,p_media uuid)
RETURNS TABLE(usage_types text[],missing_types text[])
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog, pg_temp AS $$
 SELECT ARRAY(
   SELECT u.usage_type FROM app_internal.read_media_usage_links(p_hash,p_media) u
   UNION SELECT 'album' WHERE EXISTS (
    SELECT FROM media_library.album_items ai WHERE ai.media_id=p_media
      AND app_internal.can_read_resource(p_hash,ai.album_id))
   UNION SELECT 'variant' WHERE EXISTS (
    SELECT FROM media_library.media_variants v WHERE v.media_id=p_media AND v.state='ready')
   ORDER BY 1
 ), ARRAY(
   SELECT 'album' WHERE EXISTS (
    SELECT FROM media_library.album_items ai
    JOIN account_platform.resources r ON r.id=ai.album_id
    WHERE ai.media_id=p_media AND r.deleted_at IS NOT NULL
      AND r.owner_id=app_internal.session_actor(p_hash))
   UNION SELECT u.usage_type FROM media_library.media_usage_links u
    JOIN account_platform.resources r ON r.id=u.consumer_resource_id
    WHERE u.media_id=p_media AND r.deleted_at IS NOT NULL
      AND r.owner_id=app_internal.session_actor(p_hash)
   ORDER BY 1
 )
 FROM account_platform.resources source
 WHERE source.id=p_media AND source.owner_id=app_internal.session_actor(p_hash)
   AND source.module='M02' AND source.kind='media' AND app_internal.can_read_resource(p_hash,p_media)
$$;
REVOKE ALL ON FUNCTION app_internal.media_dependency_summary(text,uuid) FROM PUBLIC;
DO $grant$
BEGIN
 IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
  GRANT EXECUTE ON FUNCTION app_internal.media_dependency_summary(text,uuid) TO ourspace_runtime;
 END IF;
END;
$grant$;
