-- Media Library / Usage

CREATE FUNCTION app_internal.can_read_media_usage_consumer(
    p_session_hash TEXT,
    p_consumer_module TEXT,
    p_consumer_resource_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE
    WHEN p_consumer_module = 'M01' THEN
    EXISTS (
        SELECT 1
        FROM photobooks.diary_entries e
        JOIN account_platform.resources r ON r.id = e.id
        WHERE e.id = p_consumer_resource_id
        AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
        AND e.owner_id = app_internal.session_actor(p_session_hash)
        AND r.owner_id = e.owner_id
    ) OR EXISTS (
        SELECT 1
        FROM photobooks.pages p
        WHERE p.id = p_consumer_resource_id
        AND app_internal.can_read_photobook_page(p_session_hash, p.book_id, p.id)
    )
    ELSE app_internal.can_read_resource(p_session_hash, p_consumer_resource_id)
    END
$$;

CREATE FUNCTION app_internal.can_write_media_usage_consumer(
    p_session_hash TEXT,
    p_consumer_module TEXT,
    p_consumer_resource_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE
    WHEN p_consumer_module = 'M01' THEN
    EXISTS (
        SELECT 1
        FROM photobooks.diary_entries e
        JOIN account_platform.resources r ON r.id = e.id
        WHERE e.id = p_consumer_resource_id
        AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
        AND e.owner_id = app_internal.session_actor(p_session_hash)
        AND r.owner_id = e.owner_id
    ) OR EXISTS (
        SELECT 1
        FROM photobooks.pages p
        JOIN photobooks.photobooks b ON b.id = p.book_id
        JOIN account_platform.resources r ON r.id = b.id
        CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
        WHERE p.id = p_consumer_resource_id
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id)
        AND (
        r.owner_id = caller.actor
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = b.id AND g.grantee_id = caller.actor
        AND g.role = 'editor' AND g.revoked_at IS NULL AND s.state = 'active'
    )
        OR (p.access_mode = 'private' AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p.id AND g.grantee_id = caller.actor
        AND g.role = 'editor' AND g.revoked_at IS NULL AND s.state = 'active'
    ))
    )
    )
    ELSE EXISTS (
        SELECT 1 FROM account_platform.resources r
        CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
        WHERE r.id = p_consumer_resource_id AND r.module = p_consumer_module
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, r.id)
        AND (
        r.owner_id = caller.actor
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = r.id AND g.grantee_id = caller.actor
        AND g.role = 'editor' AND g.revoked_at IS NULL AND s.state = 'active'
    )
    )
    )
    END
$$;

CREATE FUNCTION app_internal.register_media_usage_link(
    p_session_hash TEXT,
    p_command_id UUID,
    p_media_id UUID,
    p_variant_id UUID,
    p_consumer_module TEXT,
    p_consumer_resource_id UUID,
    p_placement_id UUID,
    p_usage_type TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    media_owner UUID;
    resolved_consumer_module TEXT;
    prior app_internal.command_receipts%ROWTYPE;
    usage_id UUID;
    fingerprint TEXT;
    expected_module TEXT;
    created BOOLEAN := FALSE;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command_id IS NULL OR p_media_id IS NULL
        OR p_consumer_module IS NULL OR p_consumer_resource_id IS NULL
        OR p_placement_id IS NULL
        OR p_usage_type IS NULL OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid media usage link' USING ERRCODE = '22023';
    END IF;

    expected_module := CASE p_usage_type
    WHEN 'photobook_page' THEN 'M01'
    WHEN 'diary_entry' THEN 'M01'
    WHEN 'place' THEN 'M03'
    WHEN 'visit' THEN 'M03'
    WHEN 'date_plan' THEN 'M03'
    WHEN 'trip' THEN 'M04'
    WHEN 'activity' THEN 'M04'
    WHEN 'trip_recap' THEN 'M04'
    WHEN 'event' THEN 'M05'
    WHEN 'anniversary' THEN 'M05'
    WHEN 'inspiration' THEN 'M06'
    WHEN 'receipt' THEN 'M07'
    WHEN 'moment' THEN 'M08'
    WHEN 'capsule' THEN 'M08'
    WHEN 'avatar' THEN 'M10'
    WHEN 'cover' THEN 'M10'
    ELSE NULL
    END;
    IF expected_module IS NULL OR expected_module <> p_consumer_module THEN
        RAISE EXCEPTION 'invalid media usage target' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command_id::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_media_id, p_variant_id, p_consumer_module, p_consumer_resource_id, p_placement_id,
        p_usage_type, p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command_id;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.usage.link'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'media usage command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.owner_id INTO media_owner
    FROM media_library.media m JOIN account_platform.resources r ON r.id = m.id
    WHERE m.id = p_media_id AND r.module = 'M02' AND r.kind = 'media'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, m.id)
    FOR SHARE OF r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'media usage source denied' USING ERRCODE = '42501';
    END IF;
    IF p_variant_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM media_library.media_variants v
        WHERE v.id = p_variant_id AND v.media_id = p_media_id AND v.state = 'ready'
    ) THEN
        RAISE EXCEPTION 'media usage variant unavailable' USING ERRCODE = '22023';
    END IF;

    SELECT r.module INTO resolved_consumer_module FROM account_platform.resources r
    WHERE r.id = p_consumer_resource_id AND r.module = p_consumer_module
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND app_internal.can_write_media_usage_consumer(
        p_session_hash, p_consumer_module, p_consumer_resource_id
    )
    FOR SHARE OF r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'media usage consumer denied' USING ERRCODE = '42501';
    END IF;

    SELECT id INTO usage_id FROM media_library.media_usage_links
    WHERE media_library.media_usage_links.media_id = p_media_id
        AND media_library.media_usage_links.variant_id IS NOT DISTINCT
        FROM p_variant_id
        AND media_library.media_usage_links.consumer_module = p_consumer_module
        AND media_library.media_usage_links.consumer_resource_id = p_consumer_resource_id
        AND media_library.media_usage_links.placement_id = p_placement_id
        AND media_library.media_usage_links.usage_type = p_usage_type
        AND media_library.media_usage_links.revoked_at IS NULL
    FOR UPDATE;
    IF NOT FOUND THEN
        usage_id := gen_random_uuid();
        INSERT INTO media_library.media_usage_links(
            id, media_id, variant_id, consumer_module, consumer_resource_id, placement_id,
            usage_type, created_by
        ) VALUES (
            usage_id, p_media_id, p_variant_id, p_consumer_module, p_consumer_resource_id,
            p_placement_id, p_usage_type, actor
        );
        created := TRUE;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command_id, 'M02', 'media.usage.link', fingerprint, usage_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command_id, 'M02', 'media.usage.link', usage_id);
    IF created THEN
        INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
            source_revision, event_type)
        VALUES (gen_random_uuid(), actor, p_command_id, 'M02', usage_id, 1, 'media.usage.linked');
    END IF;
    RETURN usage_id;
END
$$;

CREATE FUNCTION app_internal.revoke_media_usage_link(
    p_session_hash TEXT,
    p_command_id UUID,
    p_usage_id UUID,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    usage_row media_library.media_usage_links%ROWTYPE;
    media_owner UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command_id IS NULL OR p_usage_id IS NULL
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid media usage revoke' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command_id::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_usage_id, p_confirmed)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command_id;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.usage.revoke'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'media usage command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT u.* INTO usage_row FROM media_library.media_usage_links u
        WHERE u.id = p_usage_id FOR UPDATE;
    IF NOT FOUND OR usage_row.revoked_at IS NOT NULL THEN
        RAISE EXCEPTION 'media usage revoke denied' USING ERRCODE = '42501';
    END IF;
    SELECT r.owner_id INTO media_owner FROM account_platform.resources r
    WHERE r.id = usage_row.media_id AND r.deleted_at IS NULL;
    IF NOT FOUND OR (actor <> media_owner AND actor <> usage_row.created_by) THEN
        RAISE EXCEPTION 'media usage revoke denied' USING ERRCODE = '42501';
    END IF;
    UPDATE media_library.media_usage_links SET revoked_at = clock_timestamp(), revoked_by = actor
        WHERE id = p_usage_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command_id, 'M02', 'media.usage.revoke', fingerprint, p_usage_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command_id, 'M02', 'media.usage.revoke', usage_row.media_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command_id, 'M02', usage_row.id, 1, 'media.usage.revoked');
    RETURN p_usage_id;
END;
$$;

CREATE FUNCTION app_internal.revoke_media_usage_link_by_consumer(
    p_session_hash TEXT,
    p_command_id UUID,
    p_usage_id UUID,
    p_consumer_module TEXT,
    p_consumer_resource_id UUID,
    p_placement_id UUID,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    usage_row media_library.media_usage_links%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command_id IS NULL OR p_usage_id IS NULL
        OR p_consumer_module NOT IN ('M01', 'M03', 'M04', 'M05', 'M06', 'M08', 'M10')
        OR p_consumer_resource_id IS NULL OR p_placement_id IS NULL
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid consumer media usage unlink' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command_id::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_usage_id, p_consumer_module, p_consumer_resource_id, p_placement_id, p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command_id;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.usage.consumer.unlink'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'consumer media usage unlink conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT u.* INTO usage_row FROM media_library.media_usage_links u
    WHERE u.id = p_usage_id AND u.consumer_module = p_consumer_module
        AND u.consumer_resource_id = p_consumer_resource_id AND u.placement_id = p_placement_id
        AND u.revoked_at IS NULL FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_write_media_usage_consumer(
        p_session_hash, p_consumer_module, p_consumer_resource_id
    ) THEN
        RAISE EXCEPTION 'consumer media usage unlink denied' USING ERRCODE = '42501';
    END IF;

    UPDATE media_library.media_usage_links SET revoked_at = clock_timestamp(), revoked_by = actor
    WHERE id = usage_row.id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command_id, 'M02', 'media.usage.consumer.unlink', fingerprint, usage_row.id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command_id, 'M02', 'media.usage.consumer.unlink', usage_row.media_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command_id, 'M02', usage_row.id, 1, 'media.usage.unlinked');
    RETURN usage_row.id;
END;
$$;

CREATE FUNCTION app_internal.read_media_usage_links(p_session_hash TEXT, p_media_id UUID)
RETURNS TABLE(
    id UUID,
    media_id UUID,
    variant_id UUID,
    consumer_module TEXT,
    consumer_resource_id UUID,
    placement_id UUID,
    usage_type TEXT,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT u.id, u.media_id, u.variant_id, u.consumer_module, u.consumer_resource_id, u.placement_id,
        u.usage_type, u.created_at
    FROM media_library.media_usage_links u
    JOIN account_platform.resources source_resource ON source_resource.id = u.media_id
    JOIN account_platform.resources consumer_resource ON consumer_resource.id = u.consumer_resource_id
    WHERE u.media_id = p_media_id AND u.revoked_at IS NULL
        AND source_resource.deleted_at IS NULL AND source_resource.access_mode = 'standard'
        AND consumer_resource.deleted_at IS NULL AND consumer_resource.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, u.media_id)
        AND app_internal.can_read_media_usage_consumer(p_session_hash, u.consumer_module, u.consumer_resource_id)
        AND (u.usage_type <> 'photobook_page' OR EXISTS (
        SELECT FROM photobooks.pages p
        CROSS JOIN LATERAL app_internal.read_photobook_source(p_session_hash, p.book_id, 'current')
        b
        CROSS JOIN LATERAL jsonb_array_elements(b.pages) page
        WHERE p.id = u.consumer_resource_id AND page->>'id' = p.id::TEXT
        AND (b.can_edit OR EXISTS (
        SELECT FROM jsonb_array_elements(page#>'{content,elements}') elem
        WHERE elem->>'id' = u.placement_id::TEXT AND elem->>'mediaId' = u.media_id::TEXT
        AND (elem->>'variantId') IS NOT DISTINCT FROM u.variant_id::TEXT
    ) OR page#>>'{content,background,mediaId}' = u.media_id::TEXT)
    ))
    ORDER BY u.created_at, u.id
$$;
