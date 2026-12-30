-- Media Library / Media Reads

CREATE FUNCTION app_internal.read_media_detail(p_session_hash TEXT, p_media UUID)
RETURNS TABLE(
    id UUID,
    title TEXT,
    description TEXT,
    mime_type TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT,
    byte_size BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.description, m.mime_type, m.created_at, m.updated_at, m.version, b.byte_size
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE m.id = p_media AND app_internal.can_read_resource(p_session_hash, m.id);
$$;

CREATE FUNCTION app_internal.read_media_favorite(p_session_hash TEXT, p_media UUID)
RETURNS TABLE(favorited BOOLEAN, version BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(f.favorited, FALSE), COALESCE(f.version, 0::BIGINT)
    FROM media_library.media m LEFT JOIN media_library.media_favorites f
    ON f.media_id = m.id AND f.account_id = app_internal.session_actor(p_session_hash)
    WHERE m.id = p_media AND app_internal.can_read_resource(p_session_hash, m.id);
$$;

CREATE FUNCTION app_internal.read_media_memory_date(p_session_hash TEXT, p_media UUID)
RETURNS TABLE(memory_date TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT to_char(m.memory_date, 'YYYY-MM-DD') FROM media_library.media m
    WHERE m.id = p_media AND app_internal.can_read_resource(p_session_hash, m.id);
$$;

CREATE FUNCTION app_internal.read_media_original_name(p_session_hash TEXT, p_media UUID)
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.original_name FROM media_library.media m
    WHERE m.id = p_media AND app_internal.can_read_resource(p_session_hash, m.id);
$$;

CREATE FUNCTION app_internal.read_media_preview_source(p_session_hash TEXT, p_media UUID)
RETURNS TABLE(
    media_id UUID,
    mime_type TEXT,
    bucket TEXT,
    object_key UUID,
    byte_size BIGINT,
    sha256 TEXT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.mime_type, b.bucket, b.object_key, b.byte_size, b.sha256
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE m.id = p_media AND m.mime_type IN ('image/jpeg', 'image/png', 'image/webp', 'image/heic')
        AND app_internal.can_read_resource(p_session_hash, m.id);
$$;

CREATE FUNCTION app_internal.read_media_tags(p_session_hash TEXT, p_media UUID)
RETURNS TABLE(id UUID, value TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT t.id, t.value FROM media_library.media_tags mt JOIN media_library.tags t ON t.id = mt.tag_id
    WHERE mt.media_id = p_media AND app_internal.can_read_resource(p_session_hash, p_media)
    ORDER BY t.value COLLATE "C", t.id;
$$;

CREATE FUNCTION app_internal.read_media_video_source(p_session_hash TEXT, p_media UUID)
RETURNS TABLE(
    media_id UUID,
    mime_type TEXT,
    bucket TEXT,
    object_key UUID,
    byte_size BIGINT,
    sha256 TEXT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.mime_type, b.bucket, b.object_key, b.byte_size, b.sha256
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE m.id = p_media AND m.mime_type IN ('video/mp4', 'video/webm')
        AND app_internal.can_read_resource(p_session_hash, m.id);
$$;

CREATE FUNCTION app_internal.resolve_readable_binary(p_session_hash TEXT, p_binary UUID)
RETURNS TABLE(
    binary_id UUID,
    resource_id UUID,
    purpose TEXT,
    bucket TEXT,
    object_key UUID,
    byte_size BIGINT,
    sha256 TEXT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT b.id, b.resource_id, b.purpose, b.bucket, b.object_key, b.byte_size, b.sha256
    FROM app_internal.binary_objects b WHERE b.id = p_binary
        AND (b.purpose <> 'variant' OR EXISTS (SELECT 1 FROM media_library.media_variants v
        WHERE v.id = b.id AND v.state = 'ready'))
        AND app_internal.can_read_resource(p_session_hash, b.resource_id)
    UNION ALL
    SELECT s.copy_id, s.copy_id, b.purpose, b.bucket, b.object_key, b.byte_size, b.sha256
    FROM media_library.media_copy_sources s JOIN app_internal.binary_objects b ON b.id = s.binary_id
    WHERE s.copy_id = p_binary AND app_internal.can_read_resource(p_session_hash, s.copy_id);
$$;

CREATE FUNCTION app_internal.resolve_media_original_download(
    p_session_hash TEXT,
    p_media UUID
)
RETURNS TABLE(binary_id UUID, original_name TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT b.id, app_internal.read_media_original_name(p_session_hash, p_media)
    FROM account_platform.resources r
    JOIN media_library.media m ON m.id = r.id
    LEFT JOIN media_library.media_copy_sources s ON s.copy_id = r.id
    JOIN app_internal.binary_objects b ON (b.resource_id = r.id AND b.purpose = 'original')
        OR (b.id = s.binary_id AND b.purpose = 'original')
    WHERE r.id = p_media AND r.module = 'M02' AND r.kind = 'media'
        AND app_internal.media_can_download_original(p_session_hash, p_media)
    ORDER BY b.created_at DESC, b.id DESC
    LIMIT 1;
$$;
