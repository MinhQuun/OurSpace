-- Media Library / Album Reads

CREATE FUNCTION app_internal.album_gallery_page(
    p_session_hash TEXT,
    p_scope TEXT,
    p_search TEXT,
    p_sort TEXT,
    p_after_key TEXT DEFAULT NULL::TEXT,
    p_after_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(
    id UUID,
    title TEXT,
    description TEXT,
    owner_id UUID,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    is_shared BOOLEAN,
    cover_media_id UUID,
    page_key TEXT,
    access_role TEXT
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_scope IS NULL OR p_scope NOT IN ('all', 'mine', 'shared', 'received')
        OR p_sort IS NULL OR p_sort NOT IN ('name', 'created', 'updated')
        OR p_search IS NULL OR length(p_search) > 200
        OR (p_after_key IS NULL) <> (p_after_id IS NULL)
        OR length(p_after_key) > 200 THEN
        RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
    END IF;
    RETURN QUERY
    WITH visible AS (
        SELECT a.id, a.title, a.description, r.owner_id, a.created_at, a.updated_at,
        EXISTS (SELECT 1 FROM app_internal.media_open_space_grants g
        WHERE g.resource_id = a.id AND g.revoked_at IS NULL) AS shared,
        CASE p_sort WHEN 'name' THEN lower(a.title)
        WHEN 'created' THEN to_char(a.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US')
        ELSE to_char(a.updated_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') END AS KEY
        FROM media_library.albums a JOIN account_platform.resources r ON r.id = a.id
        WHERE app_internal.session_actor(p_session_hash) IS NOT NULL
        AND app_internal.can_read_resource(p_session_hash, a.id)
        AND r.module = 'M02' AND r.kind = 'album' AND r.access_mode = 'standard'
        AND (p_scope <> 'received' OR r.owner_id <> app_internal.session_actor(p_session_hash))
        AND (p_scope <> 'mine' OR r.owner_id = app_internal.session_actor(p_session_hash))
        AND strpos(lower(a.title), lower(btrim(p_search))) > 0
    )
    SELECT v.id, v.title, v.description, v.owner_id, v.created_at, v.updated_at, v.shared,
        app_internal.read_album_cover(p_session_hash, v.id), v.key,
        CASE WHEN v.owner_id = app_internal.session_actor(p_session_hash) THEN 'owner'
    ELSE (SELECT g.access_role FROM app_internal.media_effective_grants(
        app_internal.session_actor(p_session_hash), v.id) g LIMIT 1) END
    FROM visible v
    WHERE (p_scope <> 'shared' OR v.shared)
        AND (p_after_id IS NULL OR
        (p_sort = 'name' AND (v.key COLLATE "C", v.id) > (p_after_key COLLATE "C", p_after_id))
        OR
        (p_sort <> 'name' AND (v.key COLLATE "C", v.id) < (p_after_key COLLATE "C", p_after_id)))
    ORDER BY CASE WHEN p_sort = 'name' THEN v.key END COLLATE "C" ASC,
        CASE WHEN p_sort <> 'name' THEN v.key END COLLATE "C" DESC,
        CASE WHEN p_sort = 'name' THEN v.id END ASC,
        CASE WHEN p_sort <> 'name' THEN v.id END DESC
    LIMIT 51;
END;
$$;

CREATE FUNCTION app_internal.list_album_choices(
    p_session_hash TEXT,
    p_after UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT a.id, a.title FROM media_library.albums a
    WHERE app_internal.session_actor(p_session_hash) IS NOT NULL
        AND app_internal.can_read_resource(p_session_hash, a.id)
        AND (p_after IS NULL OR a.id > p_after)
    ORDER BY a.id LIMIT 51;
$$;

CREATE FUNCTION app_internal.list_album_library(
    p_session_hash TEXT,
    p_scope TEXT,
    p_search TEXT,
    p_sort TEXT,
    p_after_key TEXT DEFAULT NULL::TEXT,
    p_after_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(
    id UUID,
    title TEXT,
    description TEXT,
    owner_id UUID,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    is_shared BOOLEAN,
    cover_media_id UUID,
    page_key TEXT
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_scope IS NULL OR p_scope NOT IN ('all', 'mine', 'shared')
        OR p_sort IS NULL OR p_sort NOT IN ('name', 'created', 'updated')
        OR p_search IS NULL OR length(p_search) > 200
        OR (p_after_key IS NULL) <> (p_after_id IS NULL)
        OR length(p_after_key) > 200 THEN
        RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
    END IF;
    RETURN QUERY
    WITH visible AS (
        SELECT a.id, a.title, a.description, r.owner_id, a.created_at, a.updated_at,
        EXISTS (SELECT 1 FROM app_internal.media_open_space_grants g
        WHERE g.resource_id = a.id AND g.revoked_at IS NULL) AS shared,
        CASE p_sort WHEN 'name' THEN lower(a.title)
        WHEN 'created' THEN to_char(a.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US')
        ELSE to_char(a.updated_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') END AS KEY
        FROM media_library.albums a JOIN account_platform.resources r ON r.id = a.id
        WHERE app_internal.session_actor(p_session_hash) IS NOT NULL
        AND app_internal.can_read_resource(p_session_hash, a.id)
        AND r.module = 'M02' AND r.kind = 'album' AND r.access_mode = 'standard'
        AND (p_scope <> 'mine' OR r.owner_id = app_internal.session_actor(p_session_hash))
        AND strpos(lower(a.title), lower(btrim(p_search))) > 0
    )
    SELECT v.id, v.title, v.description, v.owner_id, v.created_at, v.updated_at, v.shared,
        app_internal.read_album_cover(p_session_hash, v.id), v.key
    FROM visible v
    WHERE (p_scope <> 'shared' OR v.shared)
        AND (p_after_id IS NULL OR
        (p_sort = 'name' AND (v.key COLLATE "C", v.id) > (p_after_key COLLATE "C", p_after_id))
        OR
        (p_sort <> 'name' AND (v.key COLLATE "C", v.id) < (p_after_key COLLATE "C", p_after_id)))
    ORDER BY CASE WHEN p_sort = 'name' THEN v.key END COLLATE "C" ASC,
        CASE WHEN p_sort <> 'name' THEN v.key END COLLATE "C" DESC,
        CASE WHEN p_sort = 'name' THEN v.id END ASC,
        CASE WHEN p_sort <> 'name' THEN v.id END DESC
    LIMIT 51;
END;
$$;

CREATE FUNCTION app_internal.list_albums(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    title TEXT,
    description TEXT,
    created_by UUID,
    created_at TIMESTAMP WITH TIME ZONE,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT a.id, a.title, a.description, a.created_by, a.created_at, a.version
    FROM media_library.albums a
    JOIN account_platform.resources r ON r.id = a.id
    WHERE app_internal.session_actor(p_session_hash) IS NOT NULL
        AND app_internal.can_read_resource(p_session_hash, a.id)
        AND r.deleted_at IS NULL
    ORDER BY a.created_at DESC, a.id DESC;
$$;

CREATE FUNCTION app_internal.list_editable_album_choices(
    p_session_hash TEXT,
    p_after UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, is_shared BOOLEAN)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH caller AS (SELECT app_internal.session_actor(p_session_hash) AS actor)
    SELECT a.id, a.title, context.space_id IS NOT NULL
    FROM media_library.albums a JOIN account_platform.resources r ON r.id = a.id CROSS
        JOIN caller c
    LEFT JOIN LATERAL (
        SELECT g.space_id FROM app_internal.media_open_space_grants g
        WHERE g.resource_id = a.id AND g.revoked_at IS NULL
        AND (r.owner_id = c.actor OR (g.grantee_id = c.actor AND g.role = 'editor'))
        ORDER BY g.is_active_space DESC, g.space_id LIMIT 1
    ) context ON TRUE
    WHERE c.actor IS NOT NULL AND r.module = 'M02' AND r.kind = 'album'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, a.id)
        AND (p_after IS NULL OR a.id > p_after)
        AND ((context.space_id IS NULL AND r.owner_id = c.actor AND NOT EXISTS (
        SELECT 1 FROM app_internal.media_open_space_grants g WHERE g.resource_id = a.id
        AND g.revoked_at IS NULL))
        OR (context.space_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM account_platform.couple_spaces s
        JOIN account_platform.couple_memberships own ON own.space_id = s.id
        AND own.account_id = r.owner_id
        JOIN account_platform.couple_memberships member ON member.space_id = s.id
        AND member.account_id = c.actor
        WHERE s.id = context.space_id AND s.state = 'active')))
    ORDER BY a.id LIMIT 51;
$$;

CREATE FUNCTION app_internal.read_album_cover(p_session_hash TEXT, p_album UUID)
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT a.cover_media_id FROM media_library.albums a
    WHERE a.id = p_album AND app_internal.can_read_resource(p_session_hash, a.id)
        AND app_internal.can_read_resource(p_session_hash, a.cover_media_id);
$$;

CREATE FUNCTION app_internal.read_album_detail(p_session_hash TEXT, p_album UUID)
RETURNS TABLE(
    id UUID,
    title TEXT,
    description TEXT,
    version TEXT,
    can_edit BOOLEAN,
    is_shared BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH caller AS (SELECT app_internal.session_actor(p_session_hash) AS actor)
    SELECT a.id, a.title, a.description, a.version::TEXT,
        ((context.space_id IS NULL AND r.owner_id = c.actor AND NOT EXISTS (
        SELECT 1 FROM app_internal.media_open_space_grants g WHERE g.resource_id = a.id
        AND g.revoked_at IS NULL))
        OR (context.space_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM account_platform.couple_spaces s
        JOIN account_platform.couple_memberships own ON own.space_id = s.id
        AND own.account_id = r.owner_id
        JOIN account_platform.couple_memberships member ON member.space_id = s.id
        AND member.account_id = c.actor
        WHERE s.id = context.space_id AND s.state = 'active'))),
        EXISTS (SELECT 1 FROM app_internal.media_open_space_grants g
        WHERE g.resource_id = a.id AND g.revoked_at IS NULL)
    FROM media_library.albums a JOIN account_platform.resources r ON r.id = a.id CROSS
        JOIN caller c
    LEFT JOIN LATERAL (
        SELECT g.space_id FROM app_internal.media_open_space_grants g
        WHERE g.resource_id = a.id AND g.revoked_at IS NULL
        AND (r.owner_id = c.actor OR (g.grantee_id = c.actor AND g.role = 'editor'))
        ORDER BY g.is_active_space DESC, g.space_id LIMIT 1
    ) context ON TRUE
    WHERE a.id = p_album AND c.actor IS NOT NULL AND r.module = 'M02'
        AND r.kind = 'album'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, a.id);
$$;

CREATE FUNCTION app_internal.search_media_album_page(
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
    p_album UUID,
    p_before_time TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_before_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT, created_at TEXT, byte_size BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.mime_type, m.created_at::TEXT, b.byte_size
    FROM media_library.media m CROSS JOIN (SELECT name FROM pg_catalog.pg_timezone_names
        WHERE name = COALESCE(p_timezone, 'UTC')) z
    LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    LEFT JOIN media_library.album_items album_member ON p_album IS NOT NULL
        AND album_member.album_id = p_album AND album_member.media_id = m.id
    WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND (p_album IS NULL OR (app_internal.can_read_resource(p_session_hash, p_album)
        AND album_member.media_id IS NOT NULL))
        AND (p_uploaded_from IS NULL OR (p_uploaded_from BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND (m.created_at AT TIME ZONE z.name)::DATE >= p_uploaded_from))
        AND (p_uploaded_to IS NULL OR (p_uploaded_to BETWEEN DATE '0001-01-01'
        AND DATE '9999-12-31' AND (m.created_at AT TIME ZONE z.name)::DATE <= p_uploaded_to))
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
        AND ((p_album IS NULL AND ((p_before_time IS NULL AND p_before_id IS NULL)
        OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND (m.created_at, m.id) < (
        p_before_time, p_before_id))))
        OR (p_album IS NOT NULL AND ((p_before_time IS NULL AND p_before_id IS NULL)
        OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM media_library.album_items cursor_member
        WHERE cursor_member.album_id = p_album AND cursor_member.media_id = p_before_id
        AND (album_member.position, m.id) > (cursor_member.position, p_before_id))))))
    ORDER BY CASE WHEN p_album IS NOT NULL THEN album_member.position END ASC NULLS LAST,
        CASE WHEN p_album IS NULL THEN m.created_at END DESC NULLS LAST,
        CASE WHEN p_album IS NOT NULL THEN m.id END ASC NULLS LAST,
        CASE WHEN p_album IS NULL THEN m.id END DESC NULLS LAST
    LIMIT 51;
$$;
