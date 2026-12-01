CREATE INDEX m02_media_memory_timeline_page
 ON m02.media(memory_date DESC,created_at DESC,id DESC)
 WHERE memory_date IS NOT NULL;

CREATE INDEX m02_media_capture_timeline_page
 ON m02.media(captured_local_at DESC,created_at DESC,id DESC)
 WHERE captured_local_at IS NOT NULL;

CREATE FUNCTION app_internal.search_media_timeline_page(
 p_session_hash text,p_query text,p_tag text,p_favorites boolean,p_type text,p_uploader uuid,
 p_memory_from date,p_memory_to date,p_uploaded_from date,p_uploaded_to date,p_timezone text,
 p_capture_from date,p_capture_to date,p_album uuid,p_sort text,
 p_before_missing boolean,p_before_sort timestamp without time zone,
 p_before_created timestamptz,p_before_id uuid
)
RETURNS TABLE(
 id uuid,title text,mime_type text,created_at text,byte_size bigint,
 timeline_date text,timeline_missing boolean,sort_value text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 IF p_sort NOT IN ('memory','captured','uploaded') THEN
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
  SELECT m.id,m.title,m.mime_type,m.created_at,b.byte_size,
   CASE p_sort
    WHEN 'memory' THEN m.memory_date::timestamp without time zone
    WHEN 'captured' THEN m.captured_local_at
    ELSE m.created_at AT TIME ZONE 'UTC'
   END AS sort_at,
   CASE p_sort
    WHEN 'memory' THEN m.memory_date::text
    WHEN 'captured' THEN m.captured_local_at::date::text
    ELSE (m.created_at AT TIME ZONE coalesce(p_timezone,'UTC'))::date::text
   END AS timeline_date
  FROM m02.media m
  JOIN pg_catalog.pg_timezone_names z ON z.name=coalesce(p_timezone,'UTC')
  LEFT JOIN m02.media_copy_sources s ON s.copy_id=m.id
  JOIN app_internal.binary_objects b ON b.id=s.binary_id
   OR (s.copy_id IS NULL AND b.resource_id=m.id AND b.purpose='original')
  WHERE app_internal.can_read_resource(p_session_hash,m.id)
   AND (p_album IS NULL OR (app_internal.can_read_resource(p_session_hash,p_album)
    AND EXISTS(SELECT 1 FROM m02.media_album ma JOIN m02.album a ON a.id=ma.album_id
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
    OR strpos(lower(coalesce(m.description,'')),lower(p_query))>0
    OR EXISTS(SELECT 1 FROM m02.media_tags mt JOIN m02.tags t ON t.id=mt.tag_id
     WHERE mt.media_id=m.id AND strpos(lower(t.value),lower(p_query))>0))
   AND (p_tag IS NULL OR EXISTS(SELECT 1 FROM m02.media_tags mt JOIN m02.tags t ON t.id=mt.tag_id
    WHERE mt.media_id=m.id AND t.value=p_tag))
   AND (NOT coalesce(p_favorites,false) OR EXISTS(SELECT 1 FROM m02.media_favorites f
    WHERE f.media_id=m.id AND f.account_id=app_internal.session_actor(p_session_hash) AND f.favorited))
 )
 SELECT s.id,s.title,s.mime_type,s.created_at::text,s.byte_size,s.timeline_date,
  s.sort_at IS NULL,s.sort_at::text
 FROM scoped s
 WHERE (p_before_missing IS NULL AND p_before_sort IS NULL AND p_before_created IS NULL AND p_before_id IS NULL)
  OR (p_before_missing=false AND (s.sort_at IS NULL OR
      (s.sort_at IS NOT NULL AND (s.sort_at,s.created_at,s.id)<(p_before_sort,p_before_created,p_before_id))))
  OR (p_before_missing=true AND s.sort_at IS NULL
      AND (s.created_at,s.id)<(p_before_created,p_before_id))
 ORDER BY (s.sort_at IS NULL),s.sort_at DESC,s.created_at DESC,s.id DESC
 LIMIT 51;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.search_media_timeline_page(text,text,text,boolean,text,uuid,date,date,date,date,text,date,date,uuid,text,boolean,timestamp without time zone,timestamptz,uuid) FROM PUBLIC;
