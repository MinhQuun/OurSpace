-- Media Library / Album Writes

CREATE FUNCTION app_internal.add_media_to_album(
    p_session_hash TEXT,
    p_command UUID,
    p_album_id UUID,
    p_media_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    album_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_album_id IS NULL OR p_media_id IS NULL THEN
        RAISE EXCEPTION 'invalid add media to album' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_album_edit(p_session_hash, p_album_id);
    IF NOT EXISTS (SELECT 1 FROM media_library.media WHERE id = p_media_id)
        OR NOT app_internal.can_read_resource(p_session_hash, p_media_id) THEN
        RAISE EXCEPTION 'media not readable' USING ERRCODE = '42501';
    END IF;
    IF NOT app_internal.can_read_resource(p_session_hash, p_album_id) THEN
        RAISE EXCEPTION 'album not readable' USING ERRCODE = '42501';
    END IF;
    IF NOT app_internal.can_read_resource(p_session_hash, p_media_id) THEN
        RAISE EXCEPTION 'media not readable' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_command, p_album_id, p_media_id)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.add_to_album'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN TRUE;
    END IF;
    INSERT INTO media_library.album_items(media_id, album_id) VALUES (p_media_id, p_album_id)
    ON CONFLICT DO NOTHING;
    UPDATE media_library.albums SET updated_at = clock_timestamp()
        WHERE id = p_album_id
    RETURNING version INTO album_revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.add_to_album', fingerprint, p_album_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.add_to_album', p_album_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_album_id, album_revision,
        'media.added_to_album');
    RETURN TRUE;
END;
$$;

CREATE FUNCTION app_internal.add_media_to_album_decision(
    p_session_hash TEXT,
    p_command UUID,
    p_album UUID,
    p_media UUID,
    p_mode TEXT,
    p_source_version BIGINT,
    p_confirmed BOOLEAN,
    p_can_download BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    target_space UUID;
    recipient UUID;
    result UUID;
    source account_platform.resources%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    IF p_command IS NULL OR p_album IS NULL OR p_media IS NULL OR p_mode IS NULL
        OR p_mode NOT IN ('private', 'share_existing', 'shared_copy')
        OR p_confirmed IS DISTINCT FROM TRUE
        OR p_can_download IS NULL OR (p_mode = 'private' AND p_can_download)
        OR (p_mode <> 'private' AND (p_source_version IS NULL OR p_source_version < 1)) THEN
        RAISE EXCEPTION 'explicit decision required' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_album_edit(p_session_hash, p_album);
    SELECT * INTO source FROM account_platform.resources WHERE id = p_media FOR UPDATE;
    IF NOT FOUND OR source.module <> 'M02' OR source.kind <> 'media'
        OR NOT app_internal.can_read_resource(p_session_hash, p_media) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_mode <> 'private' THEN
        IF source.owner_id <> actor THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        SELECT g.space_id INTO target_space FROM app_internal.media_open_space_grants g
        JOIN account_platform.resources r ON r.id = g.resource_id
        WHERE g.resource_id = p_album AND g.revoked_at IS NULL
            AND (r.owner_id = actor OR (g.grantee_id = actor AND g.role = 'editor'))
        ORDER BY g.is_active_space DESC, g.space_id LIMIT 1;
        SELECT m.account_id INTO recipient FROM account_platform.couple_memberships m
        WHERE m.space_id = target_space AND m.account_id <> actor;
        IF target_space IS NULL OR recipient IS NULL OR NOT EXISTS (
            SELECT 1 FROM account_platform.resources r WHERE r.id = p_album
            AND (r.owner_id = recipient OR EXISTS (
            SELECT 1 FROM app_internal.media_open_space_grants g WHERE g.resource_id = r.id
            AND g.space_id = target_space
            AND g.grantee_id = recipient AND g.revoked_at IS NULL))) THEN
            RAISE EXCEPTION 'shared album recipient unavailable' USING ERRCODE = '42501';
        END IF;
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_album, p_media, p_mode,
        p_source_version, p_can_download)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'album.media.decision'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    result := p_media;
    IF p_mode <> 'private' THEN
        result := app_internal.share_media(p_session_hash, gen_random_uuid(), p_media, recipient,
            target_space, p_mode, p_source_version, TRUE, p_can_download);
    END IF;
    PERFORM app_internal.add_media_to_album(p_session_hash, gen_random_uuid(), p_album, result);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'album.media.decision', fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'album.media.decision', p_album);
    RETURN result;
END;
$$;

CREATE FUNCTION app_internal.album_can_trash(p_session_hash TEXT, p_album UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (SELECT 1 FROM app_internal.read_album_detail(p_session_hash, p_album) d
        JOIN account_platform.resources r ON r.id = d.id WHERE d.can_edit
        AND r.owner_id = app_internal.session_actor(p_session_hash));
$$;

CREATE FUNCTION app_internal.apply_album_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF OLD.source_module <> 'M02' OR NEW.state = OLD.state THEN
        RETURN NEW;
    END IF;
    IF OLD.state <> 'trashed' OR NEW.state NOT IN ('restored', 'purged') THEN
        RAISE EXCEPTION 'invalid M02 trash transition' USING ERRCODE = '23505';
    END IF;

    IF OLD.source_type = 'media' THEN
        PERFORM 1 FROM account_platform.resources WHERE id = OLD.source_id
            AND owner_id = OLD.owner_id
            AND module = 'M02' AND kind = 'media' AND deleted_at IS NOT NULL FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'media unavailable' USING ERRCODE = '23505';
        END IF;
        IF NEW.state = 'restored' THEN
            IF OLD.expires_at <= clock_timestamp() THEN
                RAISE EXCEPTION 'restore expired' USING ERRCODE = '23505';
            END IF;
            UPDATE account_platform.resources SET deleted_at = NULL
                WHERE id = OLD.source_id;
            UPDATE media_library.media SET updated_at = clock_timestamp()
                WHERE id = OLD.source_id;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'media unavailable' USING ERRCODE = '23505';
            END IF;
            RETURN NEW;
        END IF;
        -- Permanent media purge needs the M02 reference and binary-retention review.
        RAISE EXCEPTION 'media purge requires dependency review' USING ERRCODE = '23505';
    END IF;

    IF OLD.source_type <> 'album' THEN
        RETURN NEW;
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = OLD.source_id
        AND owner_id = OLD.owner_id
        AND module = 'M02' AND kind = 'album' AND deleted_at IS NOT NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'album unavailable' USING ERRCODE = '23505';
    END IF;
    IF NEW.state = 'restored' THEN
        IF OLD.expires_at <= clock_timestamp() THEN
            RAISE EXCEPTION 'restore expired' USING ERRCODE = '23505';
        END IF;
        UPDATE account_platform.resources SET deleted_at = NULL WHERE id = OLD.source_id;
        UPDATE media_library.albums SET updated_at = clock_timestamp()
            WHERE id = OLD.source_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'album unavailable' USING ERRCODE = '23505';
        END IF;
    ELSE
        DELETE FROM media_library.album_items WHERE album_id = OLD.source_id;
        DELETE FROM media_library.albums WHERE id = OLD.source_id;
        UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
        WHERE resource_id = OLD.source_id AND revoked_at IS NULL;
        NEW.title_key := 'album.purged';
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.lock_album_edit(p_session_hash TEXT, p_album UUID)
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
    WHERE g.resource_id = p_album AND g.revoked_at IS NULL
        AND (r.owner_id = actor OR (g.grantee_id = actor AND g.role = 'editor'))
    ORDER BY g.is_active_space DESC, g.space_id LIMIT 1;
    IF context_space IS NOT NULL THEN
        actor := app_internal.lock_shared_resource_edit(p_session_hash, context_space, p_album);
        IF NOT EXISTS (SELECT 1 FROM app_internal.media_open_space_grants
            WHERE resource_id = p_album
            AND space_id = context_space AND revoked_at IS NULL) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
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
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_album FOR UPDATE;
    IF NOT FOUND OR resource.module <> 'M02' OR resource.kind <> 'album'
        OR resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard' THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF context_space IS NULL AND (resource.owner_id <> actor OR EXISTS (
        SELECT 1 FROM app_internal.media_open_space_grants WHERE resource_id = p_album
        AND revoked_at IS NULL)) THEN
        RAISE EXCEPTION 'shared write requires active context' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM media_library.albums WHERE id = p_album FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    RETURN actor;
END;
$$;

CREATE FUNCTION app_internal.register_album(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_description TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_title IS NULL THEN
        RAISE EXCEPTION 'invalid album registration' USING ERRCODE = '22023';
    END IF;
    IF length(btrim(p_title)) < 1 OR length(btrim(p_title)) > 200 THEN
        RAISE EXCEPTION 'invalid title' USING ERRCODE = '22023';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_command, p_title, p_description)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'album.register'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    resource_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
        VALUES (resource_id, 'M02', 'album', actor, 'standard');
    INSERT INTO media_library.albums(id, title, description, created_by)
        VALUES (resource_id, p_title, p_description, actor);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'album.register', fingerprint, resource_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'album.register', resource_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', resource_id, 1, 'album.registered');
    RETURN resource_id;
END;
$$;

CREATE FUNCTION app_internal.remove_media_from_album(
    p_session_hash TEXT,
    p_command UUID,
    p_album_id UUID,
    p_media_id UUID
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    album_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_album_id IS NULL OR p_media_id IS NULL THEN
        RAISE EXCEPTION 'invalid remove media from album' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_album_edit(p_session_hash, p_album_id);
    IF NOT EXISTS (SELECT 1 FROM media_library.media WHERE id = p_media_id)
        OR NOT app_internal.can_read_resource(p_session_hash, p_media_id) THEN
        RAISE EXCEPTION 'media not readable' USING ERRCODE = '42501';
    END IF;
    IF NOT app_internal.can_read_resource(p_session_hash, p_album_id) THEN
        RAISE EXCEPTION 'album not readable' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_command, p_album_id, p_media_id)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.remove_from_album'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN;
    END IF;
    DELETE FROM media_library.album_items WHERE media_id = p_media_id
        AND album_id = p_album_id;
    UPDATE media_library.albums SET updated_at = clock_timestamp()
        WHERE id = p_album_id
    RETURNING version INTO album_revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.remove_from_album', fingerprint, p_album_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.remove_from_album', p_album_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_album_id, album_revision,
        'media.removed_from_album');
END;
$$;

CREATE FUNCTION app_internal.reorder_album_media(
    p_session_hash TEXT,
    p_command UUID,
    p_album UUID,
    p_version BIGINT,
    p_media_ids UUID[]
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
    readable_count BIGINT;
    visible_slots INTEGER[];
    position_offset INTEGER;
BEGIN
    IF p_command IS NULL OR p_album IS NULL OR p_version IS NULL OR p_version < 1
        OR p_media_ids IS NULL OR (array_ndims(p_media_ids) IS NOT NULL
        AND array_ndims(p_media_ids) <> 1) THEN
        RAISE EXCEPTION 'invalid album media order' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_album_edit(p_session_hash, p_album);
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_album, p_version, p_media_ids)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'album.reorder_media'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT version INTO revision FROM media_library.albums WHERE id = p_album;
    IF revision <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;

    SELECT count(*) INTO readable_count FROM media_library.album_items ma
    WHERE ma.album_id = p_album AND app_internal.can_read_resource(p_session_hash, ma.media_id);
    IF cardinality(p_media_ids) <> readable_count
        OR cardinality(p_media_ids) <> (SELECT count(DISTINCT requested.media_id)
        FROM unnest(p_media_ids) requested(media_id))
        OR EXISTS (SELECT 1 FROM unnest(p_media_ids) requested(media_id)
        WHERE requested.media_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM media_library.album_items ma WHERE ma.album_id = p_album
        AND ma.media_id = requested.media_id
        AND app_internal.can_read_resource(p_session_hash, ma.media_id))) THEN
        RAISE EXCEPTION 'album membership changed' USING ERRCODE = '22023';
    END IF;

    -- Preserve the exact position slots of readable members so hidden media never
    -- moves, appears in the command payload, or affects a count returned to editor.
    SELECT array_agg(ma.position ORDER BY ma.position) INTO visible_slots
    FROM media_library.album_items ma
    WHERE ma.album_id = p_album AND app_internal.can_read_resource(p_session_hash, ma.media_id);
    SELECT COALESCE(max(ma.position), 0)+cardinality(p_media_ids)+1 INTO position_offset
    FROM media_library.album_items ma WHERE ma.album_id = p_album;
    UPDATE media_library.album_items ma SET position = ma.position+position_offset
    WHERE ma.album_id = p_album AND app_internal.can_read_resource(p_session_hash, ma.media_id);
    WITH requested AS (
        SELECT media_id, ordinality::INTEGER AS ordinal FROM unnest(p_media_ids) WITH ORDINALITY r(
        media_id, ordinality)
    )
    UPDATE media_library.album_items ma SET position = visible_slots[requested.ordinal]
    FROM requested WHERE ma.album_id = p_album AND ma.media_id = requested.media_id;

    UPDATE media_library.albums SET updated_at = clock_timestamp()
        WHERE id = p_album RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'album.reorder_media', fingerprint, p_album);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'album.reorder_media', p_album);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_album, revision, 'album.media.reordered');
    RETURN p_album;
END;
$$;

CREATE FUNCTION app_internal.set_album_cover(
    p_session_hash TEXT,
    p_command UUID,
    p_album UUID,
    p_version BIGINT,
    p_media UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_album IS NULL OR p_version IS NULL OR p_version < 1 THEN
        RAISE EXCEPTION 'invalid album cover' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_album_edit(p_session_hash, p_album);
    IF p_media IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resources r JOIN media_library.media m ON m.id = r.id
        WHERE r.id = p_media AND r.module = 'M02' AND r.kind = 'media' FOR UPDATE OF r;
        IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash, p_media) THEN
            RAISE EXCEPTION 'media not readable' USING ERRCODE = '42501';
        END IF;
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_album, p_version, p_media)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'album.cover' OR prior.request_hash <>
            fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT version INTO revision FROM media_library.albums WHERE id = p_album;
    IF revision <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;
    UPDATE media_library.albums SET cover_media_id = p_media WHERE id = p_album
        RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'album.cover', fingerprint, p_album);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'album.cover', p_album);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_album, revision, 'album.cover.updated');
    RETURN p_album;
END;
$$;

CREATE FUNCTION app_internal.trash_album(
    p_session_hash TEXT,
    p_command UUID,
    p_album UUID,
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
    revision BIGINT;
    album_title TEXT;
    context_space UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_album IS NULL OR p_version IS NULL
        OR p_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid album trash' USING ERRCODE = '22023';
    END IF;
    SELECT g.space_id INTO context_space FROM app_internal.media_open_space_grants g
    JOIN account_platform.resources r ON r.id = g.resource_id WHERE r.id = p_album
        AND r.owner_id = actor
        AND g.revoked_at IS NULL ORDER BY g.is_active_space DESC, g.space_id LIMIT 1;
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
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_album
        AND owner_id = actor
        AND module = 'M02' AND kind = 'album' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_album, p_version, p_confirmed)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'album.trash' OR prior.request_hash <>
            fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard' THEN
        RAISE EXCEPTION 'album unavailable' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.lock_album_edit(p_session_hash, p_album);
    SELECT version, title INTO revision, album_title FROM media_library.albums
        WHERE id = p_album;
    IF revision <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;
    UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version+1
        WHERE id = p_album;
    UPDATE media_library.albums SET updated_at = clock_timestamp()
        WHERE id = p_album RETURNING version INTO revision;
    INSERT INTO account_platform.trashed_items(owner_id, source_module, source_type, source_id,
        title_key)
    VALUES (actor, 'M02', 'album', p_album, album_title) RETURNING id INTO result;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'album.trash', fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'album.trash', p_album);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_album, revision, 'album.trashed');
    RETURN result;
END;
$$;

CREATE FUNCTION app_internal.update_album_metadata(
    p_session_hash TEXT,
    p_command UUID,
    p_album UUID,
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
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_album IS NULL OR p_version IS NULL OR p_version < 1
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 200 THEN
        RAISE EXCEPTION 'invalid album metadata' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_album_edit(p_session_hash, p_album);
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_album, p_version, p_title,
        p_description)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'album.metadata'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT version INTO revision FROM media_library.albums WHERE id = p_album;
    IF revision <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;
    UPDATE media_library.albums SET title = p_title, description = p_description
        WHERE id = p_album RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'album.metadata', fingerprint, p_album);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'album.metadata', p_album);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', p_album, revision, 'album.metadata.updated');
    RETURN p_album;
END;
$$;

CREATE FUNCTION media_library.assign_album_media_position()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    -- The UPSERT row lock serializes appends even when concurrent INSERTs share a snapshot.
    INSERT INTO media_library.album_media_order_sequences(album_id, next_position)
    VALUES (NEW.album_id, 1)
    ON CONFLICT(album_id) DO UPDATE
    SET next_position = media_library.album_media_order_sequences.next_position+1
    RETURNING next_position INTO NEW.position;
    RETURN NEW;
END;
$$;

CREATE FUNCTION media_library.guard_album_version()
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

CREATE FUNCTION app_internal.add_media_to_album_decision(
    p_session_hash TEXT,
    p_command UUID,
    p_album UUID,
    p_media UUID,
    p_mode TEXT,
    p_source_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT app_internal.add_media_to_album_decision(p_session_hash, p_command, p_album, p_media,
        p_mode, p_source_version, p_confirmed, FALSE);
$$;
