-- Stage 04.147: enforce winning active grant for export/download (M02-REV-01),
-- exclude archived Spaces and prefer active Space context (M02-REV-02), and
-- report accurate missing dependency kinds without revoked false positives or
-- missing trashed Photobooks (M02-REV-04).

-- M02-REV-01: keep active Space grants ahead of historical frozen/disconnecting
-- grants using the same precedence as M10 inspect_effective_resource_access (0417).
CREATE OR REPLACE FUNCTION app_internal.media_effective_grants(p_actor uuid, p_resource uuid)
RETURNS TABLE(access_role text, can_download boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog, pg_temp AS $$
 SELECT CASE WHEN s.state<>'active' THEN 'viewer' ELSE g.role::text END, g.can_download
 FROM account_platform.resource_grants g
 JOIN account_platform.couple_spaces s ON s.id=g.space_id
 LEFT JOIN account_platform.space_disconnects d ON d.space_id=s.id
 WHERE g.resource_id=p_resource AND g.grantee_id=p_actor AND g.revoked_at IS NULL
   AND g.role IN ('viewer','commenter','editor')
   AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
     AND d.processing_until>statement_timestamp()))
 ORDER BY (s.state='active') DESC,
   CASE g.role WHEN 'editor' THEN 1 WHEN 'commenter' THEN 2 ELSE 3 END,
   g.id
$$;
REVOKE ALL ON FUNCTION app_internal.media_effective_grants(uuid,uuid) FROM PUBLIC;

-- Evaluate can_download on the single winning grant row rather than any row.
CREATE OR REPLACE FUNCTION app_internal.media_actor_can_export(p_actor uuid, p_media uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM account_platform.accounts a
    JOIN account_platform.resources r ON r.id=p_media
    JOIN media_library.media m ON m.id=r.id
    LEFT JOIN media_library.media_copy_sources copy ON copy.copy_id=m.id
    WHERE a.id=p_actor AND a.state='active' AND r.id=p_media
      AND r.module='M02' AND r.kind='media' AND r.deleted_at IS NULL
      AND r.access_mode='standard'
      AND (r.owner_id=p_actor OR coalesce(
        (SELECT g.can_download FROM app_internal.media_effective_grants(p_actor,r.id) g LIMIT 1),
        false
      ))
      AND (EXISTS (SELECT 1 FROM app_internal.binary_objects b
          WHERE b.resource_id=r.id AND b.purpose='original')
        OR EXISTS (SELECT 1 FROM app_internal.binary_objects b
          WHERE b.id=copy.binary_id AND b.purpose='original'))
  );
$function$;
REVOKE ALL ON FUNCTION app_internal.media_actor_can_export(uuid,uuid) FROM PUBLIC;

-- M02-REV-02: exclude both closed and archived Spaces and expose is_active_space
-- so context_space selection deterministically prefers active over frozen Spaces.
CREATE OR REPLACE VIEW app_internal.media_open_space_grants AS
 SELECT g.resource_id,g.space_id,g.grantee_id,g.role,g.revoked_at,g.id,g.granted_by,g.can_download,
   (s.state='active') AS is_active_space
 FROM account_platform.resource_grants g
 JOIN account_platform.couple_spaces s ON s.id=g.space_id
 WHERE s.state NOT IN ('closed','archived');
REVOKE ALL ON app_internal.media_open_space_grants FROM PUBLIC;

DO $prioritize$
DECLARE
 target text;
 definition text;
 revised text;
BEGIN
 FOREACH target IN ARRAY ARRAY[
   'lock_album_edit','list_editable_album_choices','read_album_detail',
   'trash_album','trash_media','lock_media_edit','add_media_to_album_decision'
 ] LOOP
   SELECT pg_catalog.pg_get_functiondef(p.oid) INTO STRICT definition
   FROM pg_catalog.pg_proc p
   WHERE p.pronamespace='app_internal'::regnamespace
     AND p.proname=target
     AND p.prosecdef
     AND p.prosrc LIKE '%ORDER BY g.space_id%';
   revised := replace(definition,
     'ORDER BY g.space_id',
     'ORDER BY g.is_active_space DESC, g.space_id');
   IF revised=definition OR strpos(revised,'ORDER BY g.space_id')>0 THEN
     RAISE EXCEPTION 'Unexpected ORDER BY g.space_id in %',target;
   END IF;
   EXECUTE revised;
 END LOOP;
END;
$prioritize$;

-- M02-REV-04: ignore already-revoked links in missing_types and detect trashed
-- parent Photobooks when usage_type='photobook_page'.
CREATE OR REPLACE FUNCTION app_internal.media_dependency_summary(p_hash text,p_media uuid)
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
    LEFT JOIN photobooks.pages p ON u.usage_type='photobook_page' AND p.id=u.consumer_resource_id
    LEFT JOIN account_platform.resources book_r ON book_r.id=p.book_id
    WHERE u.media_id=p_media AND u.revoked_at IS NULL
      AND ((r.deleted_at IS NOT NULL AND r.owner_id=app_internal.session_actor(p_hash))
        OR (book_r.deleted_at IS NOT NULL AND book_r.owner_id=app_internal.session_actor(p_hash)))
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
