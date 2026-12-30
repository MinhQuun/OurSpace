-- A previous Space may retain its historical grant after the same pair reconnects.
CREATE FUNCTION app_internal.media_effective_grants(p_actor uuid, p_resource uuid)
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
 ORDER BY (s.state='active') DESC,g.id
$$;
REVOKE ALL ON FUNCTION app_internal.media_effective_grants(uuid,uuid) FROM PUBLIC;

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
      AND (r.owner_id=p_actor OR EXISTS (
        SELECT FROM app_internal.media_effective_grants(p_actor,r.id) g WHERE g.can_download
      ))
      AND (EXISTS (SELECT 1 FROM app_internal.binary_objects b
          WHERE b.resource_id=r.id AND b.purpose='original')
        OR EXISTS (SELECT 1 FROM app_internal.binary_objects b
          WHERE b.id=copy.binary_id AND b.purpose='original'))
  );
$function$;

CREATE OR REPLACE FUNCTION app_internal.media_can_download_original(p_session_hash text, p_media uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  SELECT app_internal.can_read_resource(p_session_hash,p_media)
    AND app_internal.media_actor_can_export(app_internal.session_actor(p_session_hash),p_media);
$function$;

CREATE OR REPLACE FUNCTION app_internal.read_media_usage_links(p_session_hash text, p_media_id uuid)
 RETURNS TABLE(id uuid, media_id uuid, variant_id uuid, consumer_module text, consumer_resource_id uuid, placement_id uuid, usage_type text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  SELECT u.id,u.media_id,u.variant_id,u.consumer_module,u.consumer_resource_id,u.placement_id,u.usage_type,u.created_at
  FROM media_library.media_usage_links u
  JOIN account_platform.resources source_resource ON source_resource.id=u.media_id
  JOIN account_platform.resources consumer_resource ON consumer_resource.id=u.consumer_resource_id
  WHERE u.media_id=p_media_id AND u.revoked_at IS NULL
    AND source_resource.deleted_at IS NULL AND source_resource.access_mode='standard'
    AND consumer_resource.deleted_at IS NULL AND consumer_resource.access_mode='standard'
    AND app_internal.can_read_resource(p_session_hash,u.media_id)
    AND app_internal.can_read_media_usage_consumer(p_session_hash,u.consumer_module,u.consumer_resource_id)
    AND (u.usage_type<>'photobook_page' OR EXISTS (
      SELECT FROM photobooks.pages p
      CROSS JOIN LATERAL app_internal.read_photobook_source(p_session_hash,p.book_id,'current') b
      CROSS JOIN LATERAL jsonb_array_elements(b.pages) page
      WHERE p.id=u.consumer_resource_id AND page->>'id'=p.id::text
        AND (b.can_edit OR EXISTS (
          SELECT FROM jsonb_array_elements(page#>'{content,elements}') elem
          WHERE elem->>'id'=u.placement_id::text AND elem->>'mediaId'=u.media_id::text
            AND (elem->>'variantId') IS NOT DISTINCT FROM u.variant_id::text
        ) OR page#>>'{content,background,mediaId}'=u.media_id::text)
    ))
  ORDER BY u.created_at,u.id
$function$;

-- Gallery-specific projection. Keep the original timeline RPC for existing callers.
CREATE FUNCTION app_internal.media_gallery_page(p_session_hash text, p_query text, p_tag text, p_favorites boolean, p_type text, p_uploader uuid, p_memory_from date, p_memory_to date, p_uploaded_from date, p_uploaded_to date, p_timezone text, p_capture_from date, p_capture_to date, p_album uuid, p_sort text, p_before_missing boolean, p_before_sort text, p_before_created timestamp with time zone, p_before_id uuid, p_shared boolean)
 RETURNS TABLE(id uuid, title text, mime_type text, created_at text, byte_size bigint, timeline_date text, timeline_missing boolean, sort_value text, access_role text, can_download boolean, captured_at text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
BEGIN
 IF p_sort NOT IN ('memory','captured','uploaded','album','name','updated')
    OR (p_sort='album' AND p_album IS NULL) THEN
  RAISE EXCEPTION 'invalid timeline sort' USING ERRCODE='22023';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=coalesce(p_timezone,'UTC')) THEN
  RAISE EXCEPTION 'invalid timezone' USING ERRCODE='22023';
 END IF;
 IF (p_before_missing IS NULL AND (p_before_sort IS NOT NULL OR p_before_created IS NOT NULL OR p_before_id IS NOT NULL))
 OR (p_before_missing IS NOT NULL AND (p_before_created IS NULL OR p_before_id IS NULL
     OR (p_before_missing AND p_before_sort IS NOT NULL)
     OR (NOT p_before_missing AND p_before_sort IS NULL))) THEN
  RAISE EXCEPTION 'invalid timeline cursor' USING ERRCODE='22023';
 END IF;
 RETURN QUERY
 WITH scoped AS (
  SELECT m.id,m.title,m.mime_type,m.created_at,b.byte_size,m.captured_local_at,
   CASE WHEN r.owner_id=app_internal.session_actor(p_session_hash) THEN 'owner'
        ELSE (SELECT g.access_role FROM app_internal.media_effective_grants(
          app_internal.session_actor(p_session_hash),m.id) g LIMIT 1) END AS access_role,
   CASE p_sort
    WHEN 'updated' THEN m.updated_at AT TIME ZONE 'UTC'
    WHEN 'memory' THEN m.memory_date::timestamp without time zone
    WHEN 'captured' THEN m.captured_local_at
    WHEN 'album' THEN timestamp '2000-01-01' - (am.position * interval '1 second')
    ELSE m.created_at AT TIME ZONE 'UTC'
   END AS sort_at,
   CASE p_sort
    WHEN 'updated' THEN (m.updated_at AT TIME ZONE coalesce(p_timezone,'UTC'))::date::text
    WHEN 'memory' THEN m.memory_date::text
    WHEN 'captured' THEN m.captured_local_at::date::text
    ELSE (m.created_at AT TIME ZONE coalesce(p_timezone,'UTC'))::date::text
   END AS timeline_date
  FROM media_library.media m
  JOIN account_platform.resources r ON r.id=m.id
  JOIN pg_catalog.pg_timezone_names z ON z.name=coalesce(p_timezone,'UTC')
  LEFT JOIN media_library.media_copy_sources s ON s.copy_id=m.id
  LEFT JOIN media_library.album_items am ON am.album_id=p_album AND am.media_id=m.id
  JOIN app_internal.binary_objects b ON b.id=s.binary_id
   OR (s.copy_id IS NULL AND b.resource_id=m.id AND b.purpose='original')
  WHERE app_internal.can_read_resource(p_session_hash,m.id)
   AND (NOT p_shared OR r.owner_id<>app_internal.session_actor(p_session_hash))
   AND (p_album IS NULL OR (app_internal.can_read_resource(p_session_hash,p_album)
    AND EXISTS(SELECT 1 FROM media_library.album_items ma JOIN media_library.albums a ON a.id=ma.album_id
     WHERE ma.album_id=p_album AND ma.media_id=m.id)))
   AND (p_memory_from IS NULL OR (p_memory_from BETWEEN DATE '0001-01-01' AND DATE '9999-12-31' AND m.memory_date>=p_memory_from))
   AND (p_memory_to IS NULL OR (p_memory_to BETWEEN DATE '0001-01-01' AND DATE '9999-12-31' AND m.memory_date<=p_memory_to))
   AND (p_memory_from IS NULL OR p_memory_to IS NULL OR p_memory_from<=p_memory_to)
   AND (p_capture_from IS NULL OR (p_capture_from BETWEEN DATE '0001-01-01' AND DATE '9999-12-31'
    AND m.captured_local_at IS NOT NULL AND m.captured_local_at::date>=p_capture_from))
   AND (p_capture_to IS NULL OR (p_capture_to BETWEEN DATE '0001-01-01' AND DATE '9999-12-31'
    AND m.captured_local_at IS NOT NULL AND m.captured_local_at::date<=p_capture_to))
   AND (p_capture_from IS NULL OR p_capture_to IS NULL OR p_capture_from<=p_capture_to)
   AND (p_uploaded_from IS NULL OR (p_uploaded_from BETWEEN DATE '0001-01-01' AND DATE '9999-12-31'
    AND (m.created_at AT TIME ZONE coalesce(p_timezone,'UTC'))::date>=p_uploaded_from))
   AND (p_uploaded_to IS NULL OR (p_uploaded_to BETWEEN DATE '0001-01-01' AND DATE '9999-12-31'
    AND (m.created_at AT TIME ZONE coalesce(p_timezone,'UTC'))::date<=p_uploaded_to))
   AND (p_uploaded_from IS NULL OR p_uploaded_to IS NULL OR p_uploaded_from<=p_uploaded_to)
   AND (p_uploader IS NULL OR m.uploaded_by=p_uploader)
   AND (p_type IS NULL OR (p_type='photo' AND m.mime_type LIKE 'image/%') OR (p_type='video' AND m.mime_type LIKE 'video/%'))
   AND (coalesce(p_query,'')='' OR strpos(lower(m.title),lower(p_query))>0
    OR strpos(lower(m.original_name),lower(p_query))>0
    OR EXISTS (SELECT FROM media_library.album_items ai JOIN media_library.albums a ON a.id=ai.album_id
      WHERE ai.media_id=m.id AND app_internal.can_read_resource(p_session_hash,a.id)
        AND strpos(lower(a.title),lower(p_query))>0)
    OR EXISTS (
      SELECT FROM app_internal.read_media_usage_links(p_session_hash,m.id) u
      LEFT JOIN photobooks.diary_entries e ON e.id=u.consumer_resource_id AND u.consumer_module='M01'
      LEFT JOIN photobooks.pages p ON p.id=u.consumer_resource_id AND u.consumer_module='M01'
      LEFT JOIN LATERAL (
        SELECT src.title,src.pages FROM app_internal.read_photobook_source(p_session_hash,p.book_id,'current') src
        WHERE p.id IS NOT NULL
      ) book ON true
      LEFT JOIN LATERAL jsonb_array_elements(book.pages) visible ON visible->>'id'=p.id::text
      LEFT JOIN food_places.visits v ON v.id=u.consumer_resource_id AND u.consumer_module='M03'
      LEFT JOIN food_places.places place ON place.id=coalesce(v.place_id,u.consumer_resource_id)
        AND u.consumer_module='M03' AND app_internal.can_read_resource(p_session_hash,place.id)
      LEFT JOIN travel_planner.trips trip ON trip.id=u.consumer_resource_id AND u.consumer_module='M04'
      LEFT JOIN couple_calendar.events ev ON ev.id=u.consumer_resource_id AND u.consumer_module='M05'
      WHERE strpos(lower(concat_ws(' ',e.title,e.place_label,visible->>'title',book.title,place.name,
        trip.title,ev.title,ev.location)),lower(p_query))>0)
    OR strpos(lower(coalesce(m.description,'')),lower(p_query))>0
    OR EXISTS(SELECT 1 FROM media_library.media_tags mt JOIN media_library.tags t ON t.id=mt.tag_id
     WHERE mt.media_id=m.id AND strpos(lower(t.value),lower(p_query))>0))
   AND (p_tag IS NULL OR EXISTS(SELECT 1 FROM media_library.media_tags mt JOIN media_library.tags t ON t.id=mt.tag_id
    WHERE mt.media_id=m.id AND t.value=p_tag))
   AND (NOT coalesce(p_favorites,false) OR EXISTS(SELECT 1 FROM media_library.media_favorites f
    WHERE f.media_id=m.id AND f.account_id=app_internal.session_actor(p_session_hash) AND f.favorited))
 )
 SELECT s.id,s.title,s.mime_type,s.created_at::text,s.byte_size,s.timeline_date,
  s.sort_at IS NULL,CASE WHEN p_sort='name' THEN lower(s.title) ELSE s.sort_at::text END,
  s.access_role,app_internal.media_can_download_original(p_session_hash,s.id),s.captured_local_at::text
 FROM scoped s
 WHERE (p_before_missing IS NULL AND p_before_sort IS NULL AND p_before_created IS NULL AND p_before_id IS NULL)
  OR (p_sort='name' AND (lower(s.title)>p_before_sort OR
       (lower(s.title)=p_before_sort AND (s.created_at,s.id)<(p_before_created,p_before_id))))
  OR (p_sort<>'name' AND p_before_missing=false AND (s.sort_at IS NULL OR
      (s.sort_at IS NOT NULL AND (s.sort_at,s.created_at,s.id)<(CASE WHEN p_sort<>'name' THEN p_before_sort::timestamp END,p_before_created,p_before_id))))
  OR (p_before_missing=true AND s.sort_at IS NULL
      AND (s.created_at,s.id)<(p_before_created,p_before_id))
 ORDER BY CASE WHEN p_sort='name' THEN lower(s.title) END,
  (s.sort_at IS NULL),s.sort_at DESC,s.created_at DESC,s.id DESC
 LIMIT 51;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.media_gallery_page(text,text,text,boolean,text,uuid,date,date,date,date,text,date,date,uuid,text,boolean,text,timestamptz,uuid,boolean) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.media_gallery_page(text,text,text,boolean,text,uuid,date,date,date,date,text,date,date,uuid,text,boolean,text,timestamptz,uuid,boolean) TO ourspace_runtime;
  END IF;
END;
$grant$;
