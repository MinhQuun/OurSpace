-- Media Library / Gallery

CREATE FUNCTION app_internal.list_favorite_media_page(
    p_session_hash TEXT,
    p_before_time TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_before_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT, created_at TEXT, byte_size BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.mime_type, m.created_at::TEXT, b.byte_size
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND EXISTS (SELECT 1 FROM media_library.media_favorites f WHERE f.media_id = m.id
        AND f.account_id = app_internal.session_actor(p_session_hash)
        AND f.favorited)
        AND ((p_before_time IS NULL AND p_before_id IS NULL)
        OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND (m.created_at, m.id) < (
        p_before_time, p_before_id)))
    ORDER BY m.created_at DESC, m.id DESC LIMIT 51;
$$;

CREATE FUNCTION app_internal.list_media(p_session_hash TEXT, p_limit INTEGER DEFAULT 50)
RETURNS TABLE(
    id UUID,
    title TEXT,
    mime_type TEXT,
    uploaded_by UUID,
    created_at TIMESTAMP WITH TIME ZONE,
    byte_size BIGINT,
    sha256 TEXT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.mime_type, m.uploaded_by, m.created_at, b.byte_size, b.sha256
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id OR (s.copy_id IS NULL
        AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE app_internal.can_read_resource(p_session_hash, m.id)
    ORDER BY m.created_at DESC, m.id DESC LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 50), 100));
$$;

CREATE FUNCTION app_internal.list_media_page(
    p_session_hash TEXT,
    p_before_time TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_before_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT, created_at TEXT, byte_size BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.mime_type, m.created_at::TEXT, b.byte_size
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND ((p_before_time IS NULL AND p_before_id IS NULL)
        OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND (m.created_at, m.id) < (
        p_before_time, p_before_id)))
    ORDER BY m.created_at DESC, m.id DESC LIMIT 51;
$$;

CREATE FUNCTION app_internal.media_gallery_page(
    p_session_hash TEXT,
    p_query TEXT,
    p_tag TEXT,
    p_favorites BOOLEAN,
    p_type TEXT,
    p_uploader UUID,
    p_memory_from DATE,
    p_memory_to DATE,
    p_uploaded_from DATE,
    p_uploaded_to DATE,
    p_timezone TEXT,
    p_capture_from DATE,
    p_capture_to DATE,
    p_album UUID,
    p_sort TEXT,
    p_before_missing BOOLEAN,
    p_before_sort TEXT,
    p_before_created TIMESTAMP WITH TIME ZONE,
    p_before_id UUID,
    p_shared BOOLEAN
)
RETURNS TABLE(
    id UUID,
    title TEXT,
    mime_type TEXT,
    created_at TEXT,
    byte_size BIGINT,
    timeline_date TEXT,
    timeline_missing BOOLEAN,
    sort_value TEXT,
    access_role TEXT,
    can_download BOOLEAN,
    captured_at TEXT
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_sort NOT IN ('memory', 'captured', 'uploaded', 'album', 'name', 'updated')
        OR (p_sort = 'album' AND p_album IS NULL) THEN
        RAISE EXCEPTION 'invalid timeline sort' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = COALESCE(p_timezone,
        'UTC')) THEN
        RAISE EXCEPTION 'invalid timezone' USING ERRCODE = '22023';
    END IF;
    IF (p_before_missing IS NULL AND (p_before_sort IS NOT NULL OR p_before_created IS NOT NULL
        OR p_before_id IS NOT NULL))
        OR (p_before_missing IS NOT NULL AND (p_before_created IS NULL
        OR p_before_id IS NULL
        OR (p_before_missing AND p_before_sort IS NOT NULL)
        OR (NOT p_before_missing AND p_before_sort IS NULL))) THEN
        RAISE EXCEPTION 'invalid timeline cursor' USING ERRCODE = '22023';
    END IF;
    RETURN QUERY
    WITH scoped AS (
        SELECT m.id, m.title, m.mime_type, m.created_at, b.byte_size, m.captured_local_at,
        CASE WHEN r.owner_id = app_internal.session_actor(p_session_hash) THEN 'owner'
        ELSE (SELECT g.access_role FROM app_internal.media_effective_grants(
        app_internal.session_actor(p_session_hash), m.id) g LIMIT 1) END AS access_role,
        CASE p_sort
        WHEN 'updated' THEN m.updated_at AT TIME ZONE 'UTC'
        WHEN 'memory' THEN m.memory_date::TIMESTAMP WITHOUT TIME ZONE
        WHEN 'captured' THEN m.captured_local_at
        WHEN 'album' THEN TIMESTAMP '2000-01-01' - (am.position * INTERVAL '1 second')
        ELSE m.created_at AT TIME ZONE 'UTC'
        END AS sort_at,
        CASE p_sort
        WHEN 'updated' THEN (m.updated_at AT TIME ZONE COALESCE(p_timezone, 'UTC'))::DATE::TEXT
        WHEN 'memory' THEN m.memory_date::TEXT
        WHEN 'captured' THEN m.captured_local_at::DATE::TEXT
        ELSE (m.created_at AT TIME ZONE COALESCE(p_timezone, 'UTC'))::DATE::TEXT
        END AS timeline_date
        FROM media_library.media m
        JOIN account_platform.resources r ON r.id = m.id
        JOIN pg_catalog.pg_timezone_names z ON z.name = COALESCE(p_timezone, 'UTC')
        LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
        LEFT JOIN media_library.album_items am ON am.album_id = p_album
        AND am.media_id = m.id
        JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
        WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND (NOT p_shared OR r.owner_id <> app_internal.session_actor(p_session_hash))
        AND (p_album IS NULL OR (app_internal.can_read_resource(p_session_hash, p_album)
        AND EXISTS (SELECT 1 FROM media_library.album_items ma JOIN media_library.albums a ON a.id =
        ma.album_id
        WHERE ma.album_id = p_album AND ma.media_id = m.id)))
        AND (p_memory_from IS NULL OR (p_memory_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND m.memory_date >= p_memory_from))
        AND (p_memory_to IS NULL OR (p_memory_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND m.memory_date <= p_memory_to))
        AND (p_memory_from IS NULL OR p_memory_to IS NULL OR p_memory_from <= p_memory_to)
        AND (p_capture_from IS NULL OR (p_capture_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND m.captured_local_at IS NOT NULL AND m.captured_local_at::DATE >= p_capture_from))
        AND (p_capture_to IS NULL OR (p_capture_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND m.captured_local_at IS NOT NULL AND m.captured_local_at::DATE <= p_capture_to))
        AND (p_capture_from IS NULL OR p_capture_to IS NULL OR p_capture_from <= p_capture_to)
        AND (p_uploaded_from IS NULL OR (p_uploaded_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND (m.created_at AT TIME ZONE COALESCE(p_timezone, 'UTC'))::DATE >= p_uploaded_from))
        AND (p_uploaded_to IS NULL OR (p_uploaded_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND (m.created_at AT TIME ZONE COALESCE(p_timezone, 'UTC'))::DATE <= p_uploaded_to))
        AND (p_uploaded_from IS NULL OR p_uploaded_to IS NULL OR p_uploaded_from <= p_uploaded_to)
        AND (p_uploader IS NULL OR m.uploaded_by = p_uploader)
        AND (p_type IS NULL OR (p_type = 'photo' AND m.mime_type LIKE 'image/%')
        OR (p_type = 'video' AND m.mime_type LIKE 'video/%'))
        AND (COALESCE(p_query, '') = '' OR strpos(lower(m.title), lower(p_query)) > 0
        OR strpos(lower(m.original_name), lower(p_query)) > 0
        OR EXISTS (SELECT FROM media_library.album_items ai JOIN media_library.albums a ON a.id = ai.album_id
        WHERE ai.media_id = m.id AND app_internal.can_read_resource(p_session_hash, a.id)
        AND strpos(lower(a.title), lower(p_query)) > 0)
        OR EXISTS (
        SELECT FROM app_internal.read_media_usage_links(p_session_hash, m.id) u
        LEFT JOIN photobooks.diary_entries e ON e.id = u.consumer_resource_id
        AND u.consumer_module = 'M01'
        LEFT JOIN photobooks.pages p ON p.id = u.consumer_resource_id
        AND u.consumer_module = 'M01'
        LEFT JOIN LATERAL (
        SELECT src.title, src.pages FROM app_internal.read_photobook_source(p_session_hash, p.book_id,
        'current') src
        WHERE p.id IS NOT NULL
    ) book ON TRUE
        LEFT JOIN LATERAL jsonb_array_elements(book.pages) visible ON visible->>'id' = p.id::TEXT
        LEFT JOIN food_places.visits v ON v.id = u.consumer_resource_id
        AND u.consumer_module = 'M03'
        LEFT JOIN food_places.places place ON place.id = COALESCE(v.place_id, u.consumer_resource_id)
        AND u.consumer_module = 'M03' AND app_internal.can_read_resource(p_session_hash, place.id)
        LEFT JOIN travel_planner.trips trip ON trip.id = u.consumer_resource_id
        AND u.consumer_module = 'M04'
        LEFT JOIN couple_calendar.events ev ON ev.id = u.consumer_resource_id
        AND u.consumer_module = 'M05'
        WHERE strpos(lower(concat_ws(' ', e.title, e.place_label, visible->>'title', book.title,
        place.name,
        trip.title, ev.title, ev.location)), lower(p_query)) > 0)
        OR strpos(lower(COALESCE(m.description, '')), lower(p_query)) > 0
        OR EXISTS (SELECT 1 FROM media_library.media_tags mt JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND strpos(lower(t.value), lower(p_query)) > 0))
        AND (p_tag IS NULL OR EXISTS (SELECT 1 FROM media_library.media_tags mt
        JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND t.value = p_tag))
        AND (NOT COALESCE(p_favorites, FALSE) OR EXISTS (SELECT 1 FROM media_library.media_favorites
        f
        WHERE f.media_id = m.id AND f.account_id = app_internal.session_actor(p_session_hash)
        AND f.favorited))
    )
    SELECT s.id, s.title, s.mime_type, s.created_at::TEXT, s.byte_size, s.timeline_date,
        s.sort_at IS NULL, CASE WHEN p_sort = 'name' THEN lower(s.title)
        ELSE s.sort_at::TEXT END,
        s.access_role, app_internal.media_can_download_original(p_session_hash, s.id), s.captured_local_at::TEXT
    FROM scoped s
    WHERE (p_before_missing IS NULL AND p_before_sort IS NULL AND p_before_created IS NULL
        AND p_before_id IS NULL)
        OR (p_sort = 'name' AND (lower(s.title) > p_before_sort OR
        (lower(s.title) = p_before_sort AND (s.created_at, s.id) < (p_before_created, p_before_id))))
        OR (p_sort <> 'name' AND p_before_missing = FALSE AND (s.sort_at IS NULL
        OR
        (s.sort_at IS NOT NULL AND (s.sort_at, s.created_at, s.id) < (CASE
        WHEN p_sort <> 'name' THEN p_before_sort::TIMESTAMP END, p_before_created, p_before_id))))
        OR (p_before_missing = TRUE AND s.sort_at IS NULL
        AND (s.created_at, s.id) < (p_before_created, p_before_id))
    ORDER BY CASE WHEN p_sort = 'name' THEN lower(s.title) END,
        (s.sort_at IS NULL), s.sort_at DESC, s.created_at DESC, s.id DESC
    LIMIT 51;
END;
$$;

CREATE FUNCTION app_internal.search_media_capture_page(
    p_session_hash TEXT,
    p_query TEXT,
    p_tag TEXT,
    p_favorites BOOLEAN,
    p_type TEXT,
    p_uploader UUID,
    p_memory_from DATE,
    p_memory_to DATE,
    p_uploaded_from DATE,
    p_uploaded_to DATE,
    p_timezone TEXT,
    p_capture_from DATE,
    p_capture_to DATE,
    p_album UUID,
    p_before_time TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_before_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT, created_at TEXT, byte_size BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.mime_type, m.created_at::TEXT, b.byte_size
    FROM media_library.media m
    CROSS JOIN (SELECT name FROM pg_catalog.pg_timezone_names WHERE name = COALESCE(p_timezone,
        'UTC')) z
    LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND (p_album IS NULL OR (app_internal.can_read_resource(p_session_hash, p_album)
        AND EXISTS (SELECT 1 FROM media_library.album_items ma JOIN media_library.albums a ON a.id =
        ma.album_id
        WHERE ma.album_id = p_album AND ma.media_id = m.id)))
        AND (p_capture_from IS NULL OR (p_capture_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND m.captured_local_at IS NOT NULL AND m.captured_local_at::DATE >= p_capture_from))
        AND (p_capture_to IS NULL OR (p_capture_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND m.captured_local_at IS NOT NULL AND m.captured_local_at::DATE <= p_capture_to))
        AND (p_capture_from IS NULL OR p_capture_to IS NULL OR p_capture_from <= p_capture_to)
        AND (p_uploaded_from IS NULL OR (p_uploaded_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND (m.created_at AT TIME ZONE z.name)::DATE >= p_uploaded_from))
        AND (p_uploaded_to IS NULL OR (p_uploaded_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND (m.created_at AT TIME ZONE z.name)::DATE <= p_uploaded_to))
        AND (p_uploaded_from IS NULL OR p_uploaded_to IS NULL OR p_uploaded_from <= p_uploaded_to)
        AND (p_memory_from IS NULL OR (p_memory_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND m.memory_date >= p_memory_from))
        AND (p_memory_to IS NULL OR (p_memory_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND m.memory_date <= p_memory_to))
        AND (p_memory_from IS NULL OR p_memory_to IS NULL OR p_memory_from <= p_memory_to)
        AND (p_uploader IS NULL OR m.uploaded_by = p_uploader)
        AND (p_type IS NULL OR (p_type = 'photo' AND m.mime_type LIKE 'image/%')
        OR (p_type = 'video' AND m.mime_type LIKE 'video/%'))
        AND (COALESCE(p_query, '') = '' OR strpos(lower(m.title), lower(p_query)) > 0
        OR strpos(lower(COALESCE(m.description, '')), lower(p_query)) > 0
        OR EXISTS (SELECT 1 FROM media_library.media_tags mt JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND strpos(lower(t.value), lower(p_query)) > 0))
        AND (p_tag IS NULL OR EXISTS (SELECT 1 FROM media_library.media_tags mt
        JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND t.value = p_tag))
        AND (NOT COALESCE(p_favorites, FALSE) OR EXISTS (SELECT 1 FROM media_library.media_favorites
        f
        WHERE f.media_id = m.id AND f.account_id = app_internal.session_actor(p_session_hash)
        AND f.favorited))
        AND ((p_before_time IS NULL AND p_before_id IS NULL)
        OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND (m.created_at, m.id) < (
        p_before_time, p_before_id)))
    ORDER BY m.created_at DESC, m.id DESC LIMIT 51;
$$;

CREATE FUNCTION app_internal.search_media_memory_page(
    p_session_hash TEXT,
    p_query TEXT,
    p_tag TEXT,
    p_favorites BOOLEAN,
    p_type TEXT,
    p_uploader UUID,
    p_memory_from DATE,
    p_memory_to DATE,
    p_before_time TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_before_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT, created_at TEXT, byte_size BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.mime_type, m.created_at::TEXT, b.byte_size
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND (p_memory_from IS NULL OR (p_memory_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND m.memory_date >= p_memory_from))
        AND (p_memory_to IS NULL OR (p_memory_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND m.memory_date <= p_memory_to))
        AND (p_memory_from IS NULL OR p_memory_to IS NULL OR p_memory_from <= p_memory_to)
        AND (p_uploader IS NULL OR m.uploaded_by = p_uploader)
        AND (p_type IS NULL OR (p_type = 'photo' AND m.mime_type LIKE 'image/%')
        OR (p_type = 'video' AND m.mime_type LIKE 'video/%'))
        AND (COALESCE(p_query, '') = '' OR strpos(lower(m.title), lower(p_query)) > 0
        OR strpos(lower(COALESCE(m.description, '')), lower(p_query)) > 0
        OR EXISTS (SELECT 1 FROM media_library.media_tags mt JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND strpos(lower(t.value), lower(p_query)) > 0))
        AND (p_tag IS NULL OR EXISTS (SELECT 1 FROM media_library.media_tags mt
        JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND t.value = p_tag))
        AND (NOT COALESCE(p_favorites, FALSE) OR EXISTS (SELECT 1 FROM media_library.media_favorites
        f
        WHERE f.media_id = m.id AND f.account_id = app_internal.session_actor(p_session_hash)
        AND f.favorited))
        AND ((p_before_time IS NULL AND p_before_id IS NULL)
        OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND (m.created_at, m.id) < (
        p_before_time, p_before_id)))
    ORDER BY m.created_at DESC, m.id DESC LIMIT 51;
$$;

CREATE FUNCTION app_internal.search_media_page(
    p_session_hash TEXT,
    p_query TEXT,
    p_tag TEXT,
    p_favorites BOOLEAN,
    p_before_time TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_before_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT, created_at TEXT, byte_size BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.mime_type, m.created_at::TEXT, b.byte_size
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND (COALESCE(p_query, '') = '' OR strpos(lower(m.title), lower(p_query)) > 0
        OR strpos(lower(COALESCE(m.description, '')), lower(p_query)) > 0
        OR EXISTS (SELECT 1 FROM media_library.media_tags mt JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND strpos(lower(t.value), lower(p_query)) > 0))
        AND (p_tag IS NULL OR EXISTS (SELECT 1 FROM media_library.media_tags mt
        JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND t.value = p_tag))
        AND (NOT COALESCE(p_favorites, FALSE) OR EXISTS (SELECT 1 FROM media_library.media_favorites
        f
        WHERE f.media_id = m.id AND f.account_id = app_internal.session_actor(p_session_hash)
        AND f.favorited))
        AND ((p_before_time IS NULL AND p_before_id IS NULL)
        OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND (m.created_at, m.id) < (
        p_before_time, p_before_id)))
    ORDER BY m.created_at DESC, m.id DESC LIMIT 51;
$$;

CREATE FUNCTION app_internal.search_media_timeline_page(
    p_session_hash TEXT,
    p_query TEXT,
    p_tag TEXT,
    p_favorites BOOLEAN,
    p_type TEXT,
    p_uploader UUID,
    p_memory_from DATE,
    p_memory_to DATE,
    p_uploaded_from DATE,
    p_uploaded_to DATE,
    p_timezone TEXT,
    p_capture_from DATE,
    p_capture_to DATE,
    p_album UUID,
    p_sort TEXT,
    p_before_missing BOOLEAN,
    p_before_sort TIMESTAMP WITHOUT TIME ZONE,
    p_before_created TIMESTAMP WITH TIME ZONE,
    p_before_id UUID
)
RETURNS TABLE(
    id UUID,
    title TEXT,
    mime_type TEXT,
    created_at TEXT,
    byte_size BIGINT,
    timeline_date TEXT,
    timeline_missing BOOLEAN,
    sort_value TEXT
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_sort NOT IN ('memory', 'captured', 'uploaded', 'album')
        OR (p_sort = 'album' AND p_album IS NULL) THEN
        RAISE EXCEPTION 'invalid timeline sort' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = COALESCE(p_timezone,
        'UTC')) THEN
        RAISE EXCEPTION 'invalid timezone' USING ERRCODE = '22023';
    END IF;
    IF (p_before_missing IS NULL AND (p_before_sort IS NOT NULL OR p_before_created IS NOT NULL
        OR p_before_id IS NOT NULL))
        OR (p_before_missing IS NOT NULL AND (p_before_created IS NULL
        OR p_before_id IS NULL
        OR (p_before_missing AND p_before_sort IS NOT NULL)
        OR (NOT p_before_missing AND p_before_sort IS NULL))) THEN
        RAISE EXCEPTION 'invalid timeline cursor' USING ERRCODE = '22023';
    END IF;
    RETURN QUERY
    WITH scoped AS (
        SELECT m.id, m.title, m.mime_type, m.created_at, b.byte_size,
        CASE p_sort
        WHEN 'memory' THEN m.memory_date::TIMESTAMP WITHOUT TIME ZONE
        WHEN 'captured' THEN m.captured_local_at
        WHEN 'album' THEN TIMESTAMP '2000-01-01' - (am.position * INTERVAL '1 second')
        ELSE m.created_at AT TIME ZONE 'UTC'
        END AS sort_at,
        CASE p_sort
        WHEN 'memory' THEN m.memory_date::TEXT
        WHEN 'captured' THEN m.captured_local_at::DATE::TEXT
        ELSE (m.created_at AT TIME ZONE COALESCE(p_timezone, 'UTC'))::DATE::TEXT
        END AS timeline_date
        FROM media_library.media m
        JOIN pg_catalog.pg_timezone_names z ON z.name = COALESCE(p_timezone, 'UTC')
        LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
        LEFT JOIN media_library.album_items am ON am.album_id = p_album
        AND am.media_id = m.id
        JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
        WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND (p_album IS NULL OR (app_internal.can_read_resource(p_session_hash, p_album)
        AND EXISTS (SELECT 1 FROM media_library.album_items ma JOIN media_library.albums a ON a.id =
        ma.album_id
        WHERE ma.album_id = p_album AND ma.media_id = m.id)))
        AND (p_memory_from IS NULL OR (p_memory_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND m.memory_date >= p_memory_from))
        AND (p_memory_to IS NULL OR (p_memory_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND m.memory_date <= p_memory_to))
        AND (p_memory_from IS NULL OR p_memory_to IS NULL OR p_memory_from <= p_memory_to)
        AND (p_capture_from IS NULL OR (p_capture_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND m.captured_local_at IS NOT NULL AND m.captured_local_at::DATE >= p_capture_from))
        AND (p_capture_to IS NULL OR (p_capture_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND m.captured_local_at IS NOT NULL AND m.captured_local_at::DATE <= p_capture_to))
        AND (p_capture_from IS NULL OR p_capture_to IS NULL OR p_capture_from <= p_capture_to)
        AND (p_uploaded_from IS NULL OR (p_uploaded_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND (m.created_at AT TIME ZONE COALESCE(p_timezone, 'UTC'))::DATE >= p_uploaded_from))
        AND (p_uploaded_to IS NULL OR (p_uploaded_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31'
        AND (m.created_at AT TIME ZONE COALESCE(p_timezone, 'UTC'))::DATE <= p_uploaded_to))
        AND (p_uploaded_from IS NULL OR p_uploaded_to IS NULL OR p_uploaded_from <= p_uploaded_to)
        AND (p_uploader IS NULL OR m.uploaded_by = p_uploader)
        AND (p_type IS NULL OR (p_type = 'photo' AND m.mime_type LIKE 'image/%')
        OR (p_type = 'video' AND m.mime_type LIKE 'video/%'))
        AND (COALESCE(p_query, '') = '' OR strpos(lower(m.title), lower(p_query)) > 0
        OR strpos(lower(COALESCE(m.description, '')), lower(p_query)) > 0
        OR EXISTS (SELECT 1 FROM media_library.media_tags mt JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND strpos(lower(t.value), lower(p_query)) > 0))
        AND (p_tag IS NULL OR EXISTS (SELECT 1 FROM media_library.media_tags mt
        JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND t.value = p_tag))
        AND (NOT COALESCE(p_favorites, FALSE) OR EXISTS (SELECT 1 FROM media_library.media_favorites
        f
        WHERE f.media_id = m.id AND f.account_id = app_internal.session_actor(p_session_hash)
        AND f.favorited))
    )
    SELECT s.id, s.title, s.mime_type, s.created_at::TEXT, s.byte_size, s.timeline_date,
        s.sort_at IS NULL, s.sort_at::TEXT
    FROM scoped s
    WHERE (p_before_missing IS NULL AND p_before_sort IS NULL AND p_before_created IS NULL
        AND p_before_id IS NULL)
        OR (p_before_missing = FALSE AND (s.sort_at IS NULL OR
        (s.sort_at IS NOT NULL AND (s.sort_at, s.created_at, s.id) < (p_before_sort,
        p_before_created, p_before_id))))
        OR (p_before_missing = TRUE AND s.sort_at IS NULL
        AND (s.created_at, s.id) < (p_before_created, p_before_id))
    ORDER BY (s.sort_at IS NULL), s.sort_at DESC, s.created_at DESC, s.id DESC
    LIMIT 51;
END;
$$;

CREATE FUNCTION app_internal.search_media_type_page(
    p_session_hash TEXT,
    p_query TEXT,
    p_tag TEXT,
    p_favorites BOOLEAN,
    p_type TEXT,
    p_before_time TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_before_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT, created_at TEXT, byte_size BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.mime_type, m.created_at::TEXT, b.byte_size
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND ((p_type = 'photo' AND m.mime_type LIKE 'image/%') OR (p_type = 'video'
        AND m.mime_type LIKE 'video/%'))
        AND (COALESCE(p_query, '') = '' OR strpos(lower(m.title), lower(p_query)) > 0
        OR strpos(lower(COALESCE(m.description, '')), lower(p_query)) > 0
        OR EXISTS (SELECT 1 FROM media_library.media_tags mt JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND strpos(lower(t.value), lower(p_query)) > 0))
        AND (p_tag IS NULL OR EXISTS (SELECT 1 FROM media_library.media_tags mt
        JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id AND t.value = p_tag))
        AND (NOT COALESCE(p_favorites, FALSE) OR EXISTS (SELECT 1 FROM media_library.media_favorites
        f
        WHERE f.media_id = m.id AND f.account_id = app_internal.session_actor(p_session_hash)
        AND f.favorited))
        AND ((p_before_time IS NULL AND p_before_id IS NULL)
        OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND (m.created_at, m.id) < (
        p_before_time, p_before_id)))
    ORDER BY m.created_at DESC, m.id DESC LIMIT 51;
$$;
