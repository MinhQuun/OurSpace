-- Media Library / Media Writes

CREATE FUNCTION app_internal.copy_media_memory_date()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    UPDATE media_library.media target SET memory_date = source.memory_date,
        memory_date_set_by = source.memory_date_set_by, memory_date_set_at = source.memory_date_set_at
    FROM media_library.media source WHERE target.id = NEW.copy_id AND source.id = NEW.source_media_id
        AND source.memory_date_set_by IS NOT NULL;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.copy_media_tags()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    INSERT INTO media_library.media_tags(media_id, tag_id)
    SELECT NEW.copy_id, tag_id FROM media_library.media_tags WHERE media_id = NEW.source_media_id;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.find_media_duplicates(
    p_session_hash TEXT,
    p_sha256 TEXT,
    p_byte_size BIGINT,
    p_after UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
    SELECT m.id, m.title, m.mime_type
    FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE p_sha256 ~ '^[a-f0-9]{64}$' AND p_byte_size > 0
        AND b.sha256 = p_sha256 AND b.byte_size = p_byte_size
        AND app_internal.can_read_resource(p_session_hash, m.id)
        AND (p_after IS NULL OR m.id < p_after)
    ORDER BY m.id DESC LIMIT 51;
$_$;

CREATE FUNCTION app_internal.guard_binary_object_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    RAISE EXCEPTION 'immutable binary binding' USING ERRCODE = '42501';
END;
$$;

CREATE FUNCTION app_internal.lock_media_edit(p_session_hash TEXT, p_media UUID)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    context_space UUID;
    resource account_platform.resources%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT g.space_id INTO context_space FROM app_internal.media_open_space_grants g
    JOIN account_platform.resources r ON r.id = g.resource_id
    WHERE g.resource_id = p_media AND g.revoked_at IS NULL
        AND (r.owner_id = actor OR (g.grantee_id = actor AND g.role = 'editor'))
    ORDER BY g.is_active_space DESC, g.space_id LIMIT 1;
    IF context_space IS NOT NULL THEN
        actor := app_internal.lock_shared_resource_edit(p_session_hash, context_space, p_media);
    ELSE
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
            AND token_hash = p_session_hash
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_media FOR UPDATE;
    IF NOT FOUND OR resource.module <> 'M02' OR resource.kind <> 'media'
        OR resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard' THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF context_space IS NULL AND (resource.owner_id <> actor OR EXISTS (
        SELECT 1 FROM app_internal.media_open_space_grants WHERE resource_id = p_media
        AND revoked_at IS NULL)) THEN
        RAISE EXCEPTION 'shared write requires active context' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM media_library.media WHERE id = p_media FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    RETURN actor;
END;
$$;

CREATE FUNCTION app_internal.media_dependency_summary(p_hash TEXT, p_media UUID)
RETURNS TABLE(usage_types TEXT[], missing_types TEXT[])
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT ARRAY(
        SELECT u.usage_type FROM app_internal.read_media_usage_links(p_hash, p_media) u
        UNION SELECT 'album' WHERE EXISTS (
        SELECT FROM media_library.album_items ai WHERE ai.media_id = p_media
        AND app_internal.can_read_resource(p_hash, ai.album_id))
        UNION SELECT 'variant' WHERE EXISTS (
        SELECT FROM media_library.media_variants v WHERE v.media_id = p_media
        AND v.state = 'ready')
        ORDER BY 1
    ), ARRAY(
        SELECT 'album' WHERE EXISTS (
        SELECT FROM media_library.album_items ai
        JOIN account_platform.resources r ON r.id = ai.album_id
        WHERE ai.media_id = p_media AND r.deleted_at IS NOT NULL
        AND r.owner_id = app_internal.session_actor(p_hash))
        UNION SELECT u.usage_type FROM media_library.media_usage_links u
        JOIN account_platform.resources r ON r.id = u.consumer_resource_id
        LEFT JOIN photobooks.pages p ON u.usage_type = 'photobook_page'
        AND p.id = u.consumer_resource_id
        LEFT JOIN account_platform.resources book_r ON book_r.id = p.book_id
        WHERE u.media_id = p_media AND u.revoked_at IS NULL
        AND ((r.deleted_at IS NOT NULL AND r.owner_id = app_internal.session_actor(p_hash))
        OR (book_r.deleted_at IS NOT NULL AND book_r.owner_id = app_internal.session_actor(p_hash)))
        ORDER BY 1
    )
    FROM account_platform.resources source
    WHERE source.id = p_media AND source.owner_id = app_internal.session_actor(p_hash)
        AND source.module = 'M02' AND source.kind = 'media' AND app_internal.can_read_resource(
        p_hash, p_media)
$$;

CREATE FUNCTION app_internal.media_metadata_edit_context(p_session_hash TEXT, p_media UUID)
RETURNS TABLE(space_id UUID)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH target AS (
        SELECT r.*, app_internal.session_actor(p_session_hash) AS actor
        FROM account_platform.resources r JOIN media_library.media m ON m.id = r.id
        WHERE r.id = p_media AND r.module = 'M02' AND r.kind = 'media'
        AND app_internal.can_read_resource(p_session_hash, r.id)
    ), choices AS (
        SELECT NULL::UUID AS space_id FROM target r
        WHERE r.owner_id = r.actor AND NOT EXISTS (SELECT 1 FROM app_internal.media_open_space_grants
        g
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL)
        UNION
        SELECT s.id FROM target r JOIN app_internal.media_open_space_grants g ON g.resource_id = r.id
        AND g.revoked_at IS NULL
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        JOIN account_platform.couple_memberships own ON own.space_id = s.id
        AND own.account_id = r.owner_id
        JOIN account_platform.couple_memberships caller ON caller.space_id = s.id
        AND caller.account_id = r.actor
        WHERE r.actor = r.owner_id OR (g.grantee_id = r.actor AND g.role = 'editor')
    ) SELECT space_id FROM choices ORDER BY space_id NULLS FIRST LIMIT 1;
$$;

CREATE FUNCTION app_internal.media_storage_dashboard(p_session_hash TEXT)
RETURNS TABLE(
    photo_count BIGINT,
    video_count BIGINT,
    logical_asset_count BIGINT,
    trash_asset_count BIGINT,
    original_bytes NUMERIC,
    preview_variant_bytes NUMERIC,
    trash_bytes NUMERIC,
    total_bytes NUMERIC,
    recent_uploads JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH actor AS (
        SELECT app_internal.session_actor(p_session_hash) AS account_id
    ), owned AS (
        SELECT m.id, m.title, m.mime_type, m.created_at, r.deleted_at
        FROM actor a
        JOIN account_platform.resources r ON r.owner_id = a.account_id
        AND r.module = 'M02' AND r.kind = 'media'
        JOIN media_library.media m ON m.id = r.id
    ), stored AS (
        SELECT b.byte_size::NUMERIC AS byte_size, r.deleted_at, b.purpose
        FROM actor a
        JOIN account_platform.resources r ON r.owner_id = a.account_id
        AND r.module = 'M02' AND r.kind = 'media'
        JOIN app_internal.binary_objects b ON b.resource_id = r.id
        AND b.purpose IN ('original', 'preview')
        UNION ALL
        SELECT v.byte_size::NUMERIC, r.deleted_at, 'variant'::TEXT
        FROM actor a
        JOIN account_platform.resources r ON r.owner_id = a.account_id
        AND r.module = 'M02' AND r.kind = 'media'
        JOIN media_library.media_variants v ON v.media_id = r.id AND v.state = 'ready'
        WHERE v.byte_size IS NOT NULL
    )
    SELECT
    (SELECT count(*)::BIGINT FROM owned m
        WHERE m.deleted_at IS NULL AND m.mime_type LIKE 'image/%'),
        (SELECT count(*)::BIGINT FROM owned m
        WHERE m.deleted_at IS NULL AND m.mime_type LIKE 'video/%'),
        (SELECT count(*)::BIGINT FROM owned m WHERE m.deleted_at IS NULL),
        (SELECT count(*)::BIGINT FROM owned m WHERE m.deleted_at IS NOT NULL),
        COALESCE((SELECT sum(s.byte_size) FROM stored s WHERE s.purpose = 'original'), 0)::NUMERIC,
        COALESCE((SELECT sum(s.byte_size) FROM stored s WHERE s.purpose IN ('preview', 'variant')),
        0)::NUMERIC,
        COALESCE((SELECT sum(s.byte_size) FROM stored s WHERE s.deleted_at IS NOT NULL), 0)::NUMERIC,
        COALESCE((SELECT sum(s.byte_size) FROM stored s), 0)::NUMERIC,
        COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'id', recent.id, 'title', recent.title, 'mimeType', recent.mime_type, 'createdAt', recent.created_at
    ) ORDER BY recent.created_at DESC, recent.id DESC)
        FROM (
        SELECT m.id, m.title, m.mime_type, m.created_at
        FROM owned m WHERE m.deleted_at IS NULL
        ORDER BY m.created_at DESC, m.id DESC LIMIT 5
    ) recent
    ), '[]'::JSONB)
    FROM actor a
    WHERE a.account_id IS NOT NULL;
$$;

CREATE FUNCTION app_internal.record_media_capture_metadata(
    p_session_hash TEXT,
    p_upload UUID,
    p_local_at TIMESTAMP WITHOUT TIME ZONE,
    p_offset_minutes SMALLINT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    item media_library.upload_items%ROWTYPE;
    media media_library.media%ROWTYPE;
BEGIN
    IF p_upload IS NULL OR p_local_at IS NULL OR NOT isfinite(p_local_at)
        OR (p_offset_minutes IS NOT NULL AND p_offset_minutes NOT BETWEEN -840
        AND 840) THEN
        RAISE EXCEPTION 'invalid capture metadata' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO item FROM media_library.upload_items WHERE id = p_upload
        AND owner_id = actor FOR UPDATE;
    IF NOT FOUND OR item.media_id IS NULL OR item.reused OR item.cancelled_at IS NOT NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO media FROM media_library.media WHERE id = item.media_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF media.captured_local_at IS NOT NULL THEN
        IF media.captured_local_at IS DISTINCT FROM p_local_at
            OR media.captured_offset_minutes IS DISTINCT FROM p_offset_minutes THEN
            RAISE EXCEPTION 'capture metadata conflict' USING ERRCODE = '23505';
        END IF;
        RETURN media.id;
    END IF;
    UPDATE media_library.media AS target SET captured_local_at = p_local_at,
        captured_offset_minutes = p_offset_minutes, captured_provenance = 'exif:DateTimeOriginal'
    WHERE target.id = media.id;
    RETURN media.id;
END;
$$;

CREATE FUNCTION app_internal.register_media(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_mime_type TEXT,
    p_bucket TEXT,
    p_object_key UUID,
    p_byte_size BIGINT,
    p_sha256 TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource_id UUID;
    binary_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    res UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_mime_type IS NULL
        OR p_byte_size IS NULL OR p_sha256 IS NULL THEN
        RAISE EXCEPTION 'invalid media registration' USING ERRCODE = '22023';
    END IF;
    IF length(btrim(p_title)) < 1 OR length(btrim(p_title)) > 200 THEN
        RAISE EXCEPTION 'invalid title' USING ERRCODE = '22023';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_command, p_title, p_mime_type,
        p_bucket, p_object_key, p_byte_size, p_sha256)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.register'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    resource_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
        VALUES (resource_id, 'M02', 'media', actor, 'standard');
    INSERT INTO media_library.media(id, title, mime_type, uploaded_by)
        VALUES (resource_id, p_title, p_mime_type, actor);
    binary_id := gen_random_uuid();
    INSERT INTO app_internal.binary_objects(id, resource_id, purpose, bucket, object_key, byte_size,
        sha256)
    VALUES (binary_id, resource_id, 'original', p_bucket, p_object_key, p_byte_size, p_sha256);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.register', fingerprint, resource_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.register', resource_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', resource_id, 1, 'media.registered');
    RETURN resource_id;
END;
$$;

CREATE FUNCTION app_internal.set_media_favorite(
    p_session_hash TEXT,
    p_command UUID,
    p_media UUID,
    p_version BIGINT,
    p_favorited BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_version BIGINT;
    fingerprint TEXT;
    prior app_internal.command_receipts%ROWTYPE;
BEGIN
    IF p_command IS NULL OR p_media IS NULL OR p_version IS NULL OR p_version < 0
        OR p_version = 9223372036854775807 OR p_favorited IS NULL THEN
        RAISE EXCEPTION 'invalid favorite' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash AND revoked_at IS NULL AND expires_at > clock_timestamp()
        FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = p_media AND module = 'M02'
        AND kind = 'media' FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash, p_media) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_media, p_version, p_favorited)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.favorite.set'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT version INTO current_version FROM media_library.media_favorites
        WHERE account_id = actor AND media_id = p_media FOR UPDATE;
    IF COALESCE(current_version, 0) <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;
    INSERT INTO media_library.media_favorites(account_id, media_id, favorited, version)
    VALUES (actor, p_media, p_favorited, p_version+1)
    ON CONFLICT(account_id, media_id) DO UPDATE SET favorited = excluded.favorited, version =
        excluded.version, updated_at = clock_timestamp();
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.favorite.set', fingerprint, p_media);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.favorite.set', p_media);
    -- Personal preference does not mutate shared media revision or emit shared activity.
    RETURN p_media;
END;
$$;

CREATE FUNCTION app_internal.update_media_memory_date(
    p_session_hash TEXT,
    p_command UUID,
    p_media UUID,
    p_space UUID,
    p_version BIGINT,
    p_memory_date DATE
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource account_platform.resources%ROWTYPE;
    media media_library.media%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_media IS NULL OR p_version IS NULL OR p_version < 1
        OR (p_memory_date IS NOT NULL AND (NOT isfinite(p_memory_date)
        OR p_memory_date NOT BETWEEN DATE '0001-01-01' AND DATE '9999-12-31')) THEN
        RAISE EXCEPTION 'invalid memory date' USING ERRCODE = '22023';
    END IF;
    IF p_space IS NOT NULL THEN
        actor := app_internal.lock_shared_resource_edit(p_session_hash, p_space, p_media);
        IF NOT EXISTS (SELECT 1 FROM app_internal.media_open_space_grants
            WHERE resource_id = p_media
            AND space_id = p_space AND revoked_at IS NULL) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    ELSE
        actor := app_internal.session_actor(p_session_hash);
        IF actor IS NULL THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
            AND token_hash = p_session_hash
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_media FOR UPDATE;
    IF NOT FOUND OR resource.module <> 'M02' OR resource.kind <> 'media'
        OR resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard' THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_space IS NULL AND (resource.owner_id <> actor OR EXISTS (
        SELECT 1 FROM app_internal.media_open_space_grants WHERE resource_id = p_media
        AND revoked_at IS NULL)) THEN
        RAISE EXCEPTION 'shared write requires active context' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO media FROM media_library.media WHERE id = p_media FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_media, p_space, p_version,
        p_memory_date)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.memory_date.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF media.version <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;
    UPDATE media_library.media SET memory_date = p_memory_date, memory_date_set_by = actor,
        memory_date_set_at = clock_timestamp() WHERE id = p_media;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_media
        RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.memory_date.update', fingerprint, p_media);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.memory_date.update', p_media);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_media, revision,
        'media.memory_date.updated');
    RETURN p_media;
END;
$$;

CREATE FUNCTION app_internal.update_media_metadata(
    p_session_hash TEXT,
    p_command UUID,
    p_media UUID,
    p_space UUID,
    p_version BIGINT,
    p_title TEXT,
    p_description TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource account_platform.resources%ROWTYPE;
    media media_library.media%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_media IS NULL OR p_version IS NULL OR p_version < 1
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 200 THEN
        RAISE EXCEPTION 'invalid metadata' USING ERRCODE = '22023';
    END IF;
    IF p_space IS NOT NULL THEN
        actor := app_internal.lock_shared_resource_edit(p_session_hash, p_space, p_media);
        IF NOT EXISTS (SELECT 1 FROM app_internal.media_open_space_grants
            WHERE resource_id = p_media
            AND space_id = p_space AND revoked_at IS NULL) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    ELSE
        actor := app_internal.session_actor(p_session_hash);
        IF actor IS NULL THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
            AND token_hash = p_session_hash
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_media FOR UPDATE;
    IF NOT FOUND OR resource.module <> 'M02' OR resource.kind <> 'media'
        OR resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard' THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_space IS NULL AND (resource.owner_id <> actor OR EXISTS (
        SELECT 1 FROM app_internal.media_open_space_grants WHERE resource_id = p_media
        AND revoked_at IS NULL)) THEN
        RAISE EXCEPTION 'shared write requires active context' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO media FROM media_library.media WHERE id = p_media FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_media, p_space, p_version, p_title,
        p_description)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.metadata.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF media.version <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;
    UPDATE media_library.media SET title = btrim(p_title), description = p_description
        WHERE id = p_media;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_media
        RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.metadata.update', fingerprint, p_media);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.metadata.update', p_media);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_media, revision, 'media.metadata.updated');
    RETURN p_media;
END;
$$;

CREATE FUNCTION app_internal.update_media_tags(
    p_session_hash TEXT,
    p_command UUID,
    p_media UUID,
    p_space UUID,
    p_version BIGINT,
    p_tags TEXT[]
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource account_platform.resources%ROWTYPE;
    media media_library.media%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_media IS NULL OR p_version IS NULL OR p_version < 1
        OR p_tags IS NULL OR COALESCE(array_ndims(p_tags), 1) <> 1
        OR COALESCE(array_lower(p_tags, 1), 1) <> 1
        OR EXISTS (SELECT 1 FROM unnest(p_tags) t WHERE t IS NULL OR t <> btrim(t)
        OR length(t) = 0)
        OR cardinality(p_tags) <> (SELECT count(DISTINCT t) FROM unnest(p_tags) t) THEN
        RAISE EXCEPTION 'invalid tags' USING ERRCODE = '22023';
    END IF;
    IF p_space IS NOT NULL THEN
        actor := app_internal.lock_shared_resource_edit(p_session_hash, p_space, p_media);
        IF NOT EXISTS (SELECT 1 FROM app_internal.media_open_space_grants
            WHERE resource_id = p_media
            AND space_id = p_space AND revoked_at IS NULL) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    ELSE
        actor := app_internal.session_actor(p_session_hash);
        IF actor IS NULL THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
            AND token_hash = p_session_hash
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_media FOR UPDATE;
    IF NOT FOUND OR resource.module <> 'M02' OR resource.kind <> 'media'
        OR resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard' THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_space IS NULL AND (resource.owner_id <> actor OR EXISTS (
        SELECT 1 FROM app_internal.media_open_space_grants WHERE resource_id = p_media
        AND revoked_at IS NULL)) THEN
        RAISE EXCEPTION 'shared write requires active context' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO media FROM media_library.media WHERE id = p_media FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_media, p_space, p_version, p_tags)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.tags.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF media.version <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;
    INSERT INTO media_library.tags(owner_id, value) SELECT resource.owner_id, t
        FROM unnest(p_tags) t ON CONFLICT(owner_id, value) DO NOTHING;
    DELETE FROM media_library.media_tags WHERE media_id = p_media;
    INSERT INTO media_library.media_tags(media_id, tag_id) SELECT p_media, id
        FROM media_library.tags WHERE owner_id = resource.owner_id
        AND value = ANY(p_tags);
    UPDATE media_library.media SET title = title WHERE id = p_media;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_media
        RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.tags.update', fingerprint, p_media);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.tags.update', p_media);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_media, revision, 'media.tags.updated');
    RETURN p_media;
END;
$$;

CREATE FUNCTION media_library.guard_media_version()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    NEW.version := OLD.version + 1;
    NEW.updated_at := clock_timestamp();
    RETURN NEW;
END;
$$;
