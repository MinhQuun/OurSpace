-- Filter before pagination. Album access never grants original downloads.
CREATE FUNCTION app_internal.album_gallery_page(p_session_hash text, p_scope text, p_search text, p_sort text, p_after_key text DEFAULT NULL::text, p_after_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(id uuid, title text, description text, owner_id uuid, created_at timestamp with time zone, updated_at timestamp with time zone, is_shared boolean, cover_media_id uuid, page_key text, access_role text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
BEGIN
 IF p_scope IS NULL OR p_scope NOT IN ('all','mine','shared','received')
  OR p_sort IS NULL OR p_sort NOT IN ('name','created','updated')
  OR p_search IS NULL OR length(p_search)>200
  OR (p_after_key IS NULL)<>(p_after_id IS NULL)
  OR length(p_after_key)>200 THEN
  RAISE EXCEPTION 'invalid_input' USING ERRCODE='22023';
 END IF;
 RETURN QUERY
 WITH visible AS (
  SELECT a.id,a.title,a.description,r.owner_id,a.created_at,a.updated_at,
   EXISTS(SELECT 1 FROM account_platform.resource_grants g WHERE g.resource_id=a.id AND g.revoked_at IS NULL) AS shared,
   CASE p_sort WHEN 'name' THEN lower(a.title)
    WHEN 'created' THEN to_char(a.created_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US')
    ELSE to_char(a.updated_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US') END AS key
  FROM media_library.albums a JOIN account_platform.resources r ON r.id=a.id
  WHERE app_internal.session_actor(p_session_hash) IS NOT NULL
   AND app_internal.can_read_resource(p_session_hash,a.id)
   AND r.module='M02' AND r.kind='album' AND r.access_mode='standard'
   AND (p_scope<>'received' OR r.owner_id<>app_internal.session_actor(p_session_hash))
   AND (p_scope<>'mine' OR r.owner_id=app_internal.session_actor(p_session_hash))
   AND strpos(lower(a.title),lower(btrim(p_search)))>0
 )
 SELECT v.id,v.title,v.description,v.owner_id,v.created_at,v.updated_at,v.shared,
  app_internal.read_album_cover(p_session_hash,v.id),v.key,
  CASE WHEN v.owner_id=app_internal.session_actor(p_session_hash) THEN 'owner'
   ELSE (SELECT g.access_role FROM app_internal.media_effective_grants(
    app_internal.session_actor(p_session_hash),v.id) g LIMIT 1) END
 FROM visible v
 WHERE (p_scope<>'shared' OR v.shared)
  AND (p_after_id IS NULL OR
   (p_sort='name' AND (v.key COLLATE "C",v.id)>(p_after_key COLLATE "C",p_after_id)) OR
   (p_sort<>'name' AND (v.key COLLATE "C",v.id)<(p_after_key COLLATE "C",p_after_id)))
 ORDER BY CASE WHEN p_sort='name' THEN v.key END COLLATE "C" ASC,
  CASE WHEN p_sort<>'name' THEN v.key END COLLATE "C" DESC,
  CASE WHEN p_sort='name' THEN v.id END ASC,
  CASE WHEN p_sort<>'name' THEN v.id END DESC
 LIMIT 51;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.album_gallery_page(text,text,text,text,text,uuid) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.album_gallery_page(text,text,text,text,text,uuid) TO ourspace_runtime;
  END IF;
END;
$grant$;
