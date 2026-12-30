-- Media Library / Sharing

CREATE FUNCTION app_internal.media_effective_grants(p_actor UUID, p_resource UUID)
RETURNS TABLE(access_role TEXT, can_download BOOLEAN)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE WHEN s.state <> 'active' THEN 'viewer' ELSE g.role::TEXT END, g.can_download
    FROM account_platform.resource_grants g
    JOIN account_platform.couple_spaces s ON s.id = g.space_id
    LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
    WHERE g.resource_id = p_resource AND g.grantee_id = p_actor AND g.revoked_at IS NULL
        AND g.role IN ('viewer', 'commenter', 'editor')
        AND (s.state = 'active' OR (s.state IN ('disconnecting', 'frozen')
        AND d.processing_until > statement_timestamp()))
    ORDER BY (s.state = 'active') DESC,
        CASE g.role WHEN 'editor' THEN 1 WHEN 'commenter' THEN 2 ELSE 3 END,
        g.id
$$;

CREATE FUNCTION app_internal.media_actor_can_read(p_actor UUID, p_media_id UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM media_library.media m JOIN account_platform.resources r ON r.id = m.id
        WHERE m.id = p_media_id AND r.module = 'M02' AND r.kind = 'media'
        AND app_internal.resource_actor_can_read(p_actor, r.id)
    )
$$;

CREATE FUNCTION app_internal.media_sharing_version(p_session_hash TEXT, p_media UUID)
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT r.version::TEXT FROM account_platform.resources r JOIN media_library.media m ON m.id = r.id
    WHERE r.id = p_media AND r.module = 'M02' AND r.kind = 'media'
        AND r.owner_id = app_internal.session_actor(p_session_hash)
        AND app_internal.can_read_resource(p_session_hash, r.id);
$$;

CREATE FUNCTION app_internal.share_media(
    p_session_hash TEXT,
    p_command UUID,
    p_media_id UUID,
    p_grantee_id UUID,
    p_space_id UUID,
    p_mode TEXT,
    p_version BIGINT,
    p_confirmed BOOLEAN,
    p_can_download BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource account_platform.resources%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    result UUID;
    source_binary UUID;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_media_id IS NULL OR p_grantee_id IS NULL
        OR p_space_id IS NULL
        OR p_mode IS NULL OR p_mode NOT IN ('private', 'share_existing', 'shared_copy')
        OR p_version IS NULL OR p_version < 1 OR p_confirmed IS DISTINCT
        FROM TRUE
        OR p_can_download IS NULL OR (p_mode = 'private' AND p_can_download) THEN
        RAISE EXCEPTION 'explicit sharing required' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_active_space_write(p_session_hash, p_space_id);
    IF actor = p_grantee_id OR NOT EXISTS (SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.accounts a ON a.id = m.account_id WHERE m.space_id = p_space_id
        AND m.account_id = p_grantee_id AND a.state = 'active') THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_media_id
        AND owner_id = actor
        AND module = 'M02' AND kind = 'media' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_media_id, p_grantee_id, p_space_id,
        p_mode, p_version, p_can_download)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.share' OR prior.request_hash <>
            fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF resource.version <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;
    IF resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard' THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    result := p_media_id;
    IF p_mode = 'shared_copy' THEN
        SELECT b.id INTO source_binary FROM app_internal.binary_objects b
        WHERE b.resource_id = p_media_id AND b.purpose = 'original';
        IF source_binary IS NULL THEN
            SELECT s.binary_id INTO source_binary FROM media_library.media_copy_sources s
                WHERE s.copy_id = p_media_id;
        END IF;
        IF source_binary IS NULL THEN
            RAISE EXCEPTION 'source unavailable' USING ERRCODE = '42501';
        END IF;
        result := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (result, 'M02', 'media', actor);
        INSERT INTO media_library.media(id, title, description, mime_type, uploaded_by)
        SELECT result, title, description, mime_type, actor FROM media_library.media
            WHERE id = p_media_id;
        INSERT INTO media_library.media_copy_sources(copy_id, source_media_id, binary_id, created_by)
        VALUES (result, p_media_id, source_binary, actor);
    END IF;
    IF p_mode <> 'private' THEN
        INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id,
            space_id, role, can_download)
        VALUES (gen_random_uuid(), result, actor, p_grantee_id, p_space_id, 'viewer', p_can_download)
        ON CONFLICT(resource_id, grantee_id, space_id) WHERE revoked_at IS NULL
        DO UPDATE SET can_download = EXCLUDED.can_download;
        UPDATE account_platform.resources SET version = version+1 WHERE id = result
            RETURNING version INTO revision;
    ELSE
        revision := resource.version;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.share', fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.share', result);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', result, revision, 'media.sharing.decided');
    RETURN result;
END;
$$;

CREATE FUNCTION app_internal.trash_media(
    p_session_hash TEXT,
    p_command UUID,
    p_media UUID,
    p_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource account_platform.resources%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    result UUID;
    media_title TEXT;
    media_version BIGINT;
    context_space UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_media IS NULL OR p_version IS NULL
        OR p_version < 1 OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid media trash' USING ERRCODE = '22023';
    END IF;

    SELECT g.space_id INTO context_space FROM app_internal.media_open_space_grants g
    JOIN account_platform.resources r ON r.id = g.resource_id
    WHERE r.id = p_media AND r.owner_id = actor AND g.revoked_at IS NULL
    ORDER BY g.is_active_space DESC, g.space_id LIMIT 1;
    IF context_space IS NOT NULL THEN
        PERFORM app_internal.lock_active_space_write(p_session_hash, context_space);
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

    SELECT * INTO resource FROM account_platform.resources WHERE id = p_media
        AND owner_id = actor
        AND module = 'M02' AND kind = 'media' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_media, p_version, p_confirmed)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.trash' OR prior.request_hash <>
            fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard' THEN
        RAISE EXCEPTION 'media unavailable' USING ERRCODE = '42501';
    END IF;

    SELECT version, title INTO media_version, media_title FROM media_library.media
        WHERE id = p_media FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'media unavailable' USING ERRCODE = '42501';
    END IF;
    IF media_version <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;

    UPDATE account_platform.resources SET deleted_at = clock_timestamp()
        WHERE id = p_media;
    UPDATE media_library.media SET updated_at = clock_timestamp() WHERE id = p_media
        RETURNING version INTO media_version;
    INSERT INTO account_platform.trashed_items(owner_id, source_module, source_type, source_id,
        title_key)
    VALUES (actor, 'M02', 'media', p_media, media_title) RETURNING id INTO result;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.trash', fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.trash', p_media);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_media, media_version, 'media.trashed');
    RETURN result;
END;
$$;

CREATE FUNCTION app_internal.media_actor_can_export(p_actor UUID, p_media UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM account_platform.accounts a
        JOIN account_platform.resources r ON r.id = p_media
        JOIN media_library.media m ON m.id = r.id
        LEFT JOIN media_library.media_copy_sources copy ON copy.copy_id = m.id
        WHERE a.id = p_actor AND a.state = 'active' AND r.id = p_media
        AND r.module = 'M02' AND r.kind = 'media' AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND (r.owner_id = p_actor OR COALESCE(
        (SELECT g.can_download FROM app_internal.media_effective_grants(p_actor, r.id) g LIMIT 1),
        FALSE
    ))
        AND (EXISTS (SELECT 1 FROM app_internal.binary_objects b
        WHERE b.resource_id = r.id AND b.purpose = 'original')
        OR EXISTS (SELECT 1 FROM app_internal.binary_objects b
        WHERE b.id = copy.binary_id AND b.purpose = 'original'))
    );
$$;

CREATE FUNCTION app_internal.share_media(
    p_session_hash TEXT,
    p_command UUID,
    p_media_id UUID,
    p_grantee_id UUID,
    p_space_id UUID,
    p_mode TEXT,
    p_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT app_internal.share_media(p_session_hash, p_command, p_media_id, p_grantee_id, p_space_id,
        p_mode, p_version, p_confirmed, FALSE);
$$;

CREATE FUNCTION app_internal.media_can_download_original(p_session_hash TEXT, p_media UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT app_internal.can_read_resource(p_session_hash, p_media)
        AND app_internal.media_actor_can_export(app_internal.session_actor(p_session_hash), p_media);
$$;
