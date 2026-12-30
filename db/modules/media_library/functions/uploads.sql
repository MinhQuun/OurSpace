-- Media Library / Uploads

CREATE FUNCTION app_internal.begin_media_upload(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_mime TEXT,
    p_size BIGINT,
    p_sha TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    result UUID;
BEGIN
    IF p_command IS NULL OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 200
        OR p_mime IS NULL OR p_mime NOT IN ('image/jpeg', 'image/png', 'image/webp', 'image/heic',
        'video/mp4', 'video/quicktime')
        OR p_size IS NULL OR p_size <= 0 OR p_sha IS NULL OR p_sha !~ '^[a-f0-9]{64}$' THEN
        RAISE EXCEPTION 'invalid upload intent' USING ERRCODE = '22023';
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
    fingerprint := encode(sha256(convert_to(jsonb_build_array(btrim(p_title), p_mime, p_size, p_sha)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'upload.begin'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    INSERT INTO media_library.upload_items(owner_id, title, mime_type, byte_size, sha256)
    VALUES (actor, btrim(p_title), p_mime, p_size, p_sha) RETURNING id INTO result;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'upload.begin', fingerprint, result);
    RETURN result;
END;
$_$;

CREATE FUNCTION app_internal.begin_media_upload_with_name(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_original_name TEXT,
    p_mime TEXT,
    p_size BIGINT,
    p_sha TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    result UUID;
BEGIN
    IF p_command IS NULL OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 200
        OR p_original_name IS NULL OR length(p_original_name) NOT BETWEEN 1
        AND 255 OR octet_length(p_original_name) > 1024
        OR btrim(p_original_name) = '' OR p_original_name ~ '[[:cntrl:]]'
        OR position('/' IN p_original_name) > 0 OR position(chr(92) IN p_original_name) > 0
        OR p_mime IS NULL OR p_mime NOT IN ('image/jpeg', 'image/png', 'image/webp', 'image/heic',
        'video/mp4', 'video/quicktime')
        OR p_size IS NULL OR p_size <= 0 OR p_sha IS NULL OR p_sha !~ '^[a-f0-9]{64}$' THEN
        RAISE EXCEPTION 'invalid upload intent' USING ERRCODE = '22023';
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
    fingerprint := encode(sha256(convert_to(jsonb_build_array(btrim(p_title), p_original_name,
        p_mime, p_size, p_sha)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'upload.begin'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    INSERT INTO media_library.upload_items(owner_id, title, original_name, mime_type, byte_size,
        sha256)
    VALUES (actor, btrim(p_title), p_original_name, p_mime, p_size, p_sha)
        RETURNING id INTO result;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'upload.begin', fingerprint, result);
    RETURN result;
END;
$_$;

CREATE FUNCTION app_internal.cancel_media_upload(p_session_hash TEXT, p_upload UUID)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    item media_library.upload_items%ROWTYPE;
    cancellation UUID := gen_random_uuid();
BEGIN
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
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF item.media_id IS NOT NULL THEN
        RAISE EXCEPTION 'already completed' USING ERRCODE = '23505';
    END IF;
    IF item.cancelled_at IS NOT NULL THEN
        RETURN;
    END IF;
    UPDATE media_library.upload_items SET cancelled_at = clock_timestamp()
        WHERE id = p_upload;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cancellation, 'M02', 'upload.cancel', encode(sha256(convert_to(item.id::TEXT,
        'UTF8')), 'hex'), item.id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cancellation, 'M02', 'upload.cancel', item.id);
END;
$$;

CREATE FUNCTION app_internal.finalize_media_upload(
    p_session_hash TEXT,
    p_upload UUID,
    p_verified_mime TEXT,
    p_verified_size BIGINT,
    p_verified_sha TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    item media_library.upload_items%ROWTYPE;
    result UUID;
BEGIN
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
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF item.cancelled_at IS NOT NULL THEN
        RAISE EXCEPTION 'cancelled upload' USING ERRCODE = '42501';
    END IF;
    IF p_verified_mime IS DISTINCT FROM item.mime_type OR p_verified_size IS DISTINCT
        FROM item.byte_size
        OR p_verified_sha IS DISTINCT FROM item.sha256 THEN
        RAISE EXCEPTION 'upload integrity mismatch' USING ERRCODE = '22023';
    END IF;
    IF item.reused THEN
        RAISE EXCEPTION 'already reused' USING ERRCODE = '23505';
    END IF;
    IF item.media_id IS NOT NULL THEN
        RETURN item.media_id;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM media_library.upload_separate_decisions
        WHERE upload_id = p_upload)
        AND EXISTS (SELECT 1 FROM app_internal.find_media_duplicates(p_session_hash, item.sha256,
        item.byte_size, NULL)) THEN
        RAISE EXCEPTION 'duplicate resolution required' USING ERRCODE = '23505';
    END IF;
    result := app_internal.register_media(p_session_hash, item.finalize_command, item.title, item.mime_type,
        item.bucket, item.object_key, item.byte_size, item.sha256);
    UPDATE media_library.upload_items SET media_id = result, completed_at = clock_timestamp()
        WHERE id = item.id;
    RETURN result;
END;
$$;

CREATE FUNCTION app_internal.list_media_uploaders(
    p_session_hash TEXT,
    p_after UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, is_self BOOLEAN, display_name TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH actor AS (SELECT app_internal.session_actor(p_session_hash) AS id),
        candidates AS (
        SELECT DISTINCT m.uploaded_by AS id FROM media_library.media m
        WHERE app_internal.can_read_resource(p_session_hash, m.id)
        AND (p_after IS NULL OR m.uploaded_by > p_after)
        ORDER BY m.uploaded_by LIMIT 51
    )
    SELECT c.id, c.id = a.id,
        CASE WHEN c.id = a.id THEN p.display_name ELSE (
        SELECT app_internal.read_partner_profile(p_session_hash, g.space_id)->>'display_name'
        FROM account_platform.profile_field_grants g
        WHERE g.profile_id = c.id AND g.grantee_id = a.id AND g.field = 'display_name'
        AND g.revoked_at IS NULL
        AND app_internal.read_partner_profile(p_session_hash, g.space_id)?'display_name'
        ORDER BY g.space_id LIMIT 1
    ) END
    FROM candidates c CROSS JOIN actor a LEFT JOIN account_platform.profiles p ON p.user_id = c.id
    ORDER BY c.id;
$$;

CREATE FUNCTION app_internal.list_pending_media_uploads(
    p_session_hash TEXT,
    p_after UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT, byte_size BIGINT, sha256 TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT u.id, u.title, u.mime_type, u.byte_size, u.sha256 FROM media_library.upload_items u
    WHERE u.owner_id = app_internal.session_actor(p_session_hash) AND u.media_id IS NULL
        AND u.cancelled_at IS NULL
        AND (p_after IS NULL OR u.id < p_after)
    ORDER BY u.id DESC LIMIT 51;
$$;

CREATE FUNCTION app_internal.persist_upload_original_name()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF OLD.media_id IS NULL AND NEW.media_id IS NOT NULL AND NOT NEW.reused
        AND NEW.original_name IS NOT NULL THEN
        UPDATE media_library.media AS target SET original_name = NEW.original_name
        WHERE target.id = NEW.media_id AND target.uploaded_by = NEW.owner_id
            AND target.original_name IS NULL;
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.read_media_upload(p_session_hash TEXT, p_upload UUID)
RETURNS TABLE(
    id UUID,
    title TEXT,
    mime_type TEXT,
    byte_size BIGINT,
    sha256 TEXT,
    bucket TEXT,
    object_key UUID,
    media_id UUID,
    completed_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT u.id, u.title, u.mime_type, u.byte_size, u.sha256, u.bucket, u.object_key, u.media_id, u.completed_at
    FROM media_library.upload_items u WHERE u.id = p_upload AND u.owner_id = app_internal.session_actor
        (p_session_hash);
$$;

CREATE FUNCTION app_internal.read_media_upload_decision(p_session_hash TEXT, p_upload UUID)
RETURNS TABLE(
    id UUID,
    title TEXT,
    mime_type TEXT,
    byte_size BIGINT,
    sha256 TEXT,
    bucket TEXT,
    object_key UUID,
    media_id UUID,
    completed_at TIMESTAMP WITH TIME ZONE,
    cancelled_at TIMESTAMP WITH TIME ZONE,
    reused BOOLEAN,
    separate BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT u.id, u.title, u.mime_type, u.byte_size, u.sha256, u.bucket, u.object_key, u.media_id, u.completed_at,
        u.cancelled_at, u.reused, EXISTS (SELECT 1 FROM media_library.upload_separate_decisions d
        WHERE d.upload_id = u.id)
    FROM media_library.upload_items u WHERE u.id = p_upload AND u.owner_id = app_internal.session_actor
        (p_session_hash);
$$;

CREATE FUNCTION app_internal.read_media_upload_resolution(p_session_hash TEXT, p_upload UUID)
RETURNS TABLE(
    id UUID,
    title TEXT,
    mime_type TEXT,
    byte_size BIGINT,
    sha256 TEXT,
    bucket TEXT,
    object_key UUID,
    media_id UUID,
    completed_at TIMESTAMP WITH TIME ZONE,
    cancelled_at TIMESTAMP WITH TIME ZONE,
    reused BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT u.id, u.title, u.mime_type, u.byte_size, u.sha256, u.bucket, u.object_key, u.media_id, u.completed_at,
        u.cancelled_at, u.reused
    FROM media_library.upload_items u WHERE u.id = p_upload AND u.owner_id = app_internal.session_actor
        (p_session_hash);
$$;

CREATE FUNCTION app_internal.read_media_upload_state(p_session_hash TEXT, p_upload UUID)
RETURNS TABLE(
    id UUID,
    title TEXT,
    mime_type TEXT,
    byte_size BIGINT,
    sha256 TEXT,
    bucket TEXT,
    object_key UUID,
    media_id UUID,
    completed_at TIMESTAMP WITH TIME ZONE,
    cancelled_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT u.id, u.title, u.mime_type, u.byte_size, u.sha256, u.bucket, u.object_key, u.media_id, u.completed_at,
        u.cancelled_at
    FROM media_library.upload_items u WHERE u.id = p_upload AND u.owner_id = app_internal.session_actor
        (p_session_hash);
$$;

CREATE FUNCTION app_internal.reuse_media_upload(
    p_session_hash TEXT,
    p_upload UUID,
    p_media UUID,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    item media_library.upload_items%ROWTYPE;
BEGIN
    IF p_confirmed IS DISTINCT FROM TRUE OR p_upload IS NULL OR p_media IS NULL THEN
        RAISE EXCEPTION 'explicit reuse required' USING ERRCODE = '22023';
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
    IF NOT FOUND OR item.cancelled_at IS NOT NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM media_library.upload_separate_decisions
        WHERE upload_id = p_upload) THEN
        RAISE EXCEPTION 'separate decision already confirmed' USING ERRCODE = '23505';
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = p_media FOR SHARE;
    IF NOT app_internal.can_read_resource(p_session_hash, p_media)
        OR NOT EXISTS (
        SELECT 1 FROM media_library.media m LEFT JOIN media_library.media_copy_sources s ON s.copy_id
        = m.id
        JOIN app_internal.binary_objects b ON b.id = s.binary_id OR (s.copy_id IS NULL
        AND b.resource_id = m.id AND b.purpose = 'original')
        WHERE m.id = p_media AND b.sha256 = item.sha256 AND b.byte_size = item.byte_size
        AND m.mime_type = item.mime_type
    ) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF item.media_id IS NOT NULL THEN
        IF item.reused AND item.media_id = p_media THEN
            RETURN p_media;
        END IF;
        RAISE EXCEPTION 'already resolved' USING ERRCODE = '23505';
    END IF;
    UPDATE media_library.upload_items SET reused = TRUE, media_id = p_media, completed_at =
        clock_timestamp() WHERE id = p_upload;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, item.finalize_command, 'M02', 'upload.reuse', encode(sha256(convert_to(
        jsonb_build_array(p_upload, p_media)::TEXT, 'UTF8')), 'hex'), p_media);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, item.finalize_command, 'M02', 'upload.reuse', p_media);
    RETURN p_media;
END;
$$;

CREATE FUNCTION app_internal.search_media_uploaded_page(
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
    p_before_time TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_before_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, title TEXT, mime_type TEXT, created_at TEXT, byte_size BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.mime_type, m.created_at::TEXT, b.byte_size
    FROM media_library.media m CROSS JOIN (SELECT name FROM pg_catalog.pg_timezone_names
        WHERE name = p_timezone) z LEFT JOIN media_library.media_copy_sources s ON s.copy_id = m.id
    JOIN app_internal.binary_objects b ON b.id = s.binary_id
        OR (s.copy_id IS NULL AND b.resource_id = m.id AND b.purpose = 'original')
    WHERE app_internal.can_read_resource(p_session_hash, m.id)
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
        AND ((p_before_time IS NULL AND p_before_id IS NULL)
        OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND (m.created_at, m.id) < (
        p_before_time, p_before_id)))
    ORDER BY m.created_at DESC, m.id DESC LIMIT 51;
$$;

CREATE FUNCTION app_internal.search_media_uploader_page(
    p_session_hash TEXT,
    p_query TEXT,
    p_tag TEXT,
    p_favorites BOOLEAN,
    p_type TEXT,
    p_uploader UUID,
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
