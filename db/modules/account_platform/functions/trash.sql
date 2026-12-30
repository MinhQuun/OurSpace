-- Account Platform / Trash

CREATE FUNCTION app_internal.guard_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    checked_at TIMESTAMPTZ := clock_timestamp();
BEGIN
    IF OLD.state <> 'trashed' OR NEW.state NOT IN ('restored', 'purged') THEN
        RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
    END IF;
    IF OLD.source_module = 'M09' THEN
        checked_at := app_internal.m09_now();
    END IF;
    IF (NEW.state = 'purged' AND checked_at < GREATEST(OLD.expires_at, OLD.trashed_at + INTERVAL
        '720 hours'))
        OR (NEW.state = 'restored' AND checked_at >= OLD.expires_at) THEN
        RAISE EXCEPTION 'trash transition unavailable' USING ERRCODE = '23505';
    END IF;

    -- A missing or mismatched child manifest must not produce a receipt or
    -- let the Trip trigger restore unrelated resources from a damaged snapshot.
    IF OLD.source_module = 'M04' AND OLD.source_type = 'trip' THEN
        PERFORM 1 FROM travel_planner.trash_contents c
        WHERE c.item_id = OLD.id FOR UPDATE OF c;
        IF NOT FOUND OR NOT app_internal.trip_trash_manifest_valid(OLD.id, OLD.source_id) THEN
            RAISE EXCEPTION 'trip recovery unavailable' USING ERRCODE = '23505';
        END IF;
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.list_trashed_items(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    source_module TEXT,
    source_type TEXT,
    source_id UUID,
    title_key TEXT,
    trashed_at TIMESTAMP WITH TIME ZONE,
    expires_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT t.id, t.source_module, t.source_type, t.source_id, t.title_key, t.trashed_at, t.expires_at
    FROM account_platform.trashed_items t
    WHERE t.owner_id = app_internal.session_actor(p_session_hash) AND t.state = 'trashed'
        AND (t.expires_at > CASE WHEN t.source_module = 'M09' THEN app_internal.m09_now()
        ELSE clock_timestamp() END
        OR (t.source_module, t.source_type) IN (('M01', 'photobook'), ('M02', 'album'), ('M04',
        'trip')))
    ORDER BY t.trashed_at DESC, t.id;
$$;

CREATE FUNCTION app_internal.trash_item_purgeable(
    p_item_id UUID,
    p_source_module TEXT,
    p_source_type TEXT,
    p_source_id UUID,
    p_trashed_at TIMESTAMP WITH TIME ZONE,
    p_expires_at TIMESTAMP WITH TIME ZONE,
    p_checked_at TIMESTAMP WITH TIME ZONE
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT GREATEST(p_expires_at, p_trashed_at + INTERVAL '720 hours') <= p_checked_at
        AND NOT (p_source_module = 'M02' AND p_source_type = 'media')
        AND NOT (p_source_module = 'M01' AND p_source_type = 'photobook'
        AND (
        EXISTS (
        SELECT 1 FROM app_internal.binary_objects o
        WHERE o.resource_id = p_source_id OR o.resource_id IN (
        SELECT p.id FROM photobooks.pages p WHERE p.book_id = p_source_id
    )
    )
        OR EXISTS (
        SELECT 1 FROM account_platform.trashed_items ti
        WHERE ti.id = p_item_id
        AND app_internal.photobook_has_partner_contribution(p_source_id, ti.owner_id)
    )
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p_source_id AND g.revoked_at IS NULL
        AND s.state <> 'active'
    )
    ))
        AND NOT (p_source_module = 'M04' AND p_source_type = 'trip'
        AND NOT app_internal.trip_trash_manifest_valid(p_item_id, p_source_id));
$$;

CREATE FUNCTION app_internal.purge_expired_trashed_items(p_session_hash TEXT)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    updated BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RETURN 0;
    END IF;
    WITH purged AS (
        UPDATE account_platform.trashed_items t SET state = 'purged'
        WHERE t.owner_id = actor
        AND t.state = 'trashed'
        AND app_internal.trash_item_purgeable(
        t.id, t.source_module, t.source_type, t.source_id, t.trashed_at, t.expires_at,
        CASE WHEN t.source_module = 'M09' THEN app_internal.m09_now()
        ELSE clock_timestamp() END
    )
        RETURNING t.id
    )
    SELECT count(*) INTO updated FROM purged;
    RETURN updated;
END
$$;

CREATE FUNCTION app_internal.purge_trashed_item(
    p_session_hash TEXT,
    p_command UUID,
    p_item UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    res UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_item IS NULL THEN
        RAISE EXCEPTION 'invalid purge' USING ERRCODE = '22023';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_item)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'trash.item.purge'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    UPDATE account_platform.trashed_items SET state = 'purged'
    WHERE id = p_item AND owner_id = actor AND state IN ('trashed', 'restored')
    RETURNING id INTO res;
    IF res IS NULL THEN
        RAISE EXCEPTION 'item not available' USING ERRCODE = '23505';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'trash.item.purge', fingerprint, res);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'trash.item.purge', res);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', res, 1, 'trash.item.purged');
    RETURN res;
END;
$$;

CREATE FUNCTION app_internal.restore_trashed_item(
    p_session_hash TEXT,
    p_command UUID,
    p_item UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    res UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_item IS NULL THEN
        RAISE EXCEPTION 'invalid restore' USING ERRCODE = '22023';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_item)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'trash.item.restore'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    UPDATE account_platform.trashed_items SET state = 'restored'
    WHERE id = p_item AND owner_id = actor AND state = 'trashed' AND expires_at > now()
    RETURNING id INTO res;
    IF res IS NULL THEN
        RAISE EXCEPTION 'item not available' USING ERRCODE = '23505';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'trash.item.restore', fingerprint, res);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'trash.item.restore', res);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', res, 1, 'trash.item.restored');
    RETURN res;
END;
$$;

CREATE FUNCTION app_internal.list_trashed_items_with_status(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    source_module TEXT,
    source_type TEXT,
    source_id UUID,
    title_key TEXT,
    trashed_at TIMESTAMP WITH TIME ZONE,
    expires_at TIMESTAMP WITH TIME ZONE,
    is_expired BOOLEAN,
    is_purgeable BOOLEAN
)
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT t.id, t.source_module, t.source_type, t.source_id, t.title_key, t.trashed_at, t.expires_at,
        (t.expires_at <= c.checked_at) AS is_expired,
        app_internal.trash_item_purgeable(
        t.id, t.source_module, t.source_type, t.source_id, t.trashed_at, t.expires_at, c.checked_at
    ) AS is_purgeable
    FROM account_platform.trashed_items t
    CROSS JOIN LATERAL (
        SELECT CASE WHEN t.source_module = 'M09' THEN app_internal.m09_now()
        ELSE clock_timestamp() END AS checked_at
    ) c
    WHERE t.owner_id = app_internal.session_actor(p_session_hash)
        AND t.state = 'trashed'
        AND (t.expires_at > c.checked_at
        OR (t.source_module, t.source_type) IN (('M01', 'photobook'), ('M02', 'album'), ('M04',
        'trip')))
    ORDER BY t.trashed_at DESC, t.id;
$$;
