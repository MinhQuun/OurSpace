-- Photobooks / Templates

CREATE FUNCTION app_internal.apply_photobook_template_to_page(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_book_version BIGINT,
    p_expected_page_version BIGINT,
    p_template_id TEXT,
    p_template_elements JSONB,
    p_confirmed BOOLEAN
)
RETURNS TABLE(recovery_id UUID, page_version BIGINT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    book photobooks.photobooks%ROWTYPE;
    page photobooks.pages%ROWTYPE;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    request_hash TEXT;
    new_recovery_id UUID;
    new_page_version BIGINT;
    book_revision BIGINT;
    valid_elements INTEGER;
    template_content JSONB;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_book_version IS NULL OR p_expected_book_version < 1
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_template_id NOT IN (
        'blank-canvas', 'one-hero-photo', 'two-polaroids', 'memory-collage', 'diary-photo',
        'minimal-magazine', 'travel-memory', 'letter-to-you', 'four-photo-grid', 'celebration'
    ) OR jsonb_typeof(p_template_elements) <> 'array'
        OR jsonb_array_length(p_template_elements) > 32 OR p_confirmed IS DISTINCT
        FROM TRUE THEN
        RAISE EXCEPTION 'invalid current Page template request' USING ERRCODE = '22023';
    END IF;
    SELECT count(*)::INTEGER INTO valid_elements
    FROM jsonb_array_elements(p_template_elements) AS item(value)
    WHERE jsonb_typeof(value) = 'object' AND value->>'role' = 'canvas'
        AND jsonb_typeof(value->'layout') = 'object'
        AND jsonb_typeof(value->'layout'->'x') = 'number'
        AND jsonb_typeof(value->'layout'->'y') = 'number'
        AND jsonb_typeof(value->'layout'->'width') = 'number'
        AND jsonb_typeof(value->'layout'->'height') = 'number'
        AND (value->'layout'->>'x')::NUMERIC >= 0 AND (value->'layout'->>'y')::NUMERIC >= 0
        AND (value->'layout'->>'width')::NUMERIC > 0 AND (value->'layout'->>'height')::NUMERIC > 0
        AND (value->'layout'->>'x')::NUMERIC+(value->'layout'->>'width')::NUMERIC <= 1
        AND (value->'layout'->>'y')::NUMERIC+(value->'layout'->>'height')::NUMERIC <= 1
        AND NOT (value ?| ARRAY['id', 'mediaId', 'variantId', 'crop', 'hidden', 'locked'])
        AND ((value->>'type' = 'text' AND jsonb_typeof(value->'text') = 'string'
        AND length(value->>'text') BETWEEN 1 AND 500)
        OR (value->>'type' = 'shape' AND value->>'shape' = 'rectangle'
        AND value->>'fillColor' ~ '^#[0-9A-Fa-f]{6}$'
        AND value->>'borderColor' ~ '^#[0-9A-Fa-f]{6}$'
        AND (value->>'borderWidth')::NUMERIC BETWEEN 0 AND 16
        AND (value->>'opacity')::NUMERIC BETWEEN 0 AND 1));
    IF valid_elements <> jsonb_array_length(p_template_elements) THEN
        RAISE EXCEPTION 'invalid current Page template elements' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    request_hash := encode(sha256(convert_to(jsonb_build_array(
        p_book_id, p_page_id, p_expected_book_version, p_expected_page_version,
        p_template_id, p_template_elements, p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.template_replace'
            OR prior.request_hash <> request_hash THEN
            RAISE EXCEPTION 'current Page template command conflict'
                USING ERRCODE = '22023';
        END IF;
        SELECT r.recovery_id, r.applied_page_version INTO new_recovery_id, new_page_version
        FROM app_internal.photobook_template_recoveries r
        WHERE r.recovery_id = prior.result_ref;
        RETURN QUERY SELECT prior.result_ref, COALESCE(new_page_version, p_expected_page_version+1);
        RETURN;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    SELECT b.* INTO book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed') FOR UPDATE;
    IF NOT FOUND OR book_resource.id IS NULL OR NOT app_internal.can_read_resource(p_session_hash,
        p_book_id)
        OR (book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    )) THEN
        RAISE EXCEPTION 'current Page template denied' USING ERRCODE = '42501';
    END IF;
    IF book.version <> p_expected_book_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    SELECT p.* INTO page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND OR page_resource.id IS NULL OR NOT app_internal.can_read_photobook_page(
        p_session_hash, p_book_id, p_page_id)
        OR (page.access_mode = 'private' AND book_resource.owner_id <> actor
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    )) THEN
        RAISE EXCEPTION 'current Page template denied' USING ERRCODE = '42501';
    END IF;
    IF page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale current Page version' USING ERRCODE = '40001';
    END IF;

    DELETE FROM app_internal.photobook_template_recoveries
    WHERE expires_at <= clock_timestamp();
    UPDATE app_internal.photobook_template_recoveries
    SET expires_at = clock_timestamp()
    WHERE page_id = p_page_id AND restored_at IS NULL AND expires_at > clock_timestamp();
    new_recovery_id := gen_random_uuid();
    INSERT INTO app_internal.photobook_template_recoveries(
        recovery_id, book_id, page_id, applied_by, prior_content, prior_media_usage_links,
        applied_page_version
    ) VALUES (
        new_recovery_id, p_book_id, p_page_id, actor, page.content,
        COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'mediaId', u.media_id, 'variantId', u.variant_id, 'placementId', u.placement_id, 'usageType',
        u.usage_type
    ) ORDER BY u.id) FROM media_library.media_usage_links u
        WHERE u.consumer_module = 'M01' AND u.consumer_resource_id = p_page_id
        AND u.revoked_at IS NULL), '[]'::JSONB),
        page.version+1
    );

    UPDATE media_library.media_usage_links SET revoked_at = clock_timestamp(), revoked_by = actor
    WHERE consumer_module = 'M01' AND consumer_resource_id = p_page_id
        AND revoked_at IS NULL;
    template_content := app_internal.with_photobook_template_slots(jsonb_build_object(
        'templateId', p_template_id,
        'elements', COALESCE((SELECT jsonb_agg(jsonb_set(value, '{id}', to_jsonb(gen_random_uuid()::TEXT),
        TRUE)
        ORDER BY ordinality) FROM jsonb_array_elements(p_template_elements)
        WITH ORDINALITY AS item(value, ordinality)), '[]'::JSONB)
    ));
    UPDATE photobooks.pages SET content = template_content, updated_at = clock_timestamp(), version
        = version+1
    WHERE id = p_page_id RETURNING version INTO new_page_version;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    UPDATE app_internal.photobook_template_recoveries AS r
    SET applied_page_version = new_page_version WHERE r.recovery_id = new_recovery_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.template_replace', request_hash,
        new_recovery_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.template_replace', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.template.replaced');
    RETURN QUERY SELECT new_recovery_id, new_page_version;
END;
$_$;

CREATE FUNCTION app_internal.create_photobook_page_from_template(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_expected_book_version BIGINT,
    p_template_id TEXT,
    p_template_elements JSONB
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    owner_id UUID;
    current_book photobooks.photobooks%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    page_id UUID;
    page_position BIGINT;
    event_revision BIGINT;
    request_hash TEXT;
    page_content JSONB;
    template_count INTEGER;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL
        OR p_expected_book_version IS NULL OR p_expected_book_version < 1
        OR p_template_id IS NULL OR p_template_id NOT IN (
        'blank-canvas', 'one-hero-photo', 'two-polaroids', 'memory-collage', 'diary-photo',
        'minimal-magazine', 'travel-memory', 'letter-to-you', 'four-photo-grid', 'celebration'
    ) OR jsonb_typeof(p_template_elements) <> 'array'
        OR jsonb_array_length(p_template_elements) > 32 THEN
        RAISE EXCEPTION 'invalid photobook template request' USING ERRCODE = '22023';
    END IF;

    SELECT count(*)::INTEGER INTO template_count
    FROM jsonb_array_elements(p_template_elements) AS element(value)
    WHERE jsonb_typeof(value) = 'object'
        AND value->>'role' = 'canvas'
        AND value ? 'layout'
        AND jsonb_typeof(value->'layout') = 'object'
        AND jsonb_typeof(value->'layout'->'x') = 'number'
        AND jsonb_typeof(value->'layout'->'y') = 'number'
        AND jsonb_typeof(value->'layout'->'width') = 'number'
        AND jsonb_typeof(value->'layout'->'height') = 'number'
        AND (value->'layout'->>'x')::NUMERIC >= 0
        AND (value->'layout'->>'y')::NUMERIC >= 0
        AND (value->'layout'->>'width')::NUMERIC > 0
        AND (value->'layout'->>'height')::NUMERIC > 0
        AND (value->'layout'->>'x')::NUMERIC+(value->'layout'->>'width')::NUMERIC <= 1
        AND (value->'layout'->>'y')::NUMERIC+(value->'layout'->>'height')::NUMERIC <= 1
        AND NOT (value ?| ARRAY['id', 'mediaId', 'variantId', 'crop', 'hidden', 'locked']);
    IF template_count <> jsonb_array_length(p_template_elements) THEN
        RAISE EXCEPTION 'invalid photobook template elements' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(p_template_elements) AS element(value)
        WHERE NOT (
        (value->>'type' = 'text' AND jsonb_typeof(value->'text') = 'string'
        AND length(value->>'text') BETWEEN 1 AND 500
        AND value - 'type' - 'role' - 'text' - 'layout' - 'typography' = '{}'::JSONB
        AND (NOT (value ? 'typography') OR (
        jsonb_typeof(value->'typography') = 'object'
        AND value->'typography'->>'fontFamily' IN ('Arial', 'Georgia', 'Trebuchet MS')
        AND (value->'typography'->>'fontSize')::INTEGER BETWEEN 8 AND 96
        AND value->'typography'->>'color' ~ '^#[0-9A-Fa-f]{6}$'
        AND value->'typography'->>'textAlign' IN ('left', 'center', 'right')
        AND (value->'typography') - 'fontFamily'::TEXT - 'fontSize'::TEXT - 'color'::TEXT -
        'textAlign'::TEXT = '{}'::JSONB
    )))
        OR
        (value->>'type' = 'shape' AND value->>'shape' = 'rectangle'
        AND value->>'fillColor' ~ '^#[0-9A-Fa-f]{6}$'
        AND value->>'borderColor' ~ '^#[0-9A-Fa-f]{6}$'
        AND (value->>'borderWidth')::NUMERIC BETWEEN 0 AND 16
        AND (value->>'opacity')::NUMERIC BETWEEN 0 AND 1
        AND value - 'type' - 'role' - 'shape' - 'fillColor' - 'borderColor'
        - 'borderWidth' - 'opacity' - 'layout' = '{}'::JSONB)
    )
    ) THEN
        RAISE EXCEPTION 'invalid photobook template elements' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    request_hash := encode(sha256(convert_to(jsonb_build_array(
        p_book_id, p_expected_book_version, p_template_id, p_template_elements
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.template_add'
            OR prior.request_hash <> request_hash THEN
            RAISE EXCEPTION 'photobook template command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT b.* INTO current_book
    FROM photobooks.photobooks b JOIN account_platform.resources r ON r.id = b.id
    WHERE b.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND b.status NOT IN ('archived', 'trashed')
        AND app_internal.can_read_resource(p_session_hash, b.id)
        AND (r.owner_id = actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = b.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ))
    FOR UPDATE OF b, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook template create denied' USING ERRCODE = '42501';
    END IF;
    owner_id := current_book.owner_id;
    IF current_book.version <> p_expected_book_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;

    page_content := app_internal.with_photobook_template_slots(jsonb_build_object(
        'templateId', p_template_id,
        'elements', COALESCE((
        SELECT jsonb_agg(jsonb_set(value, '{id}', to_jsonb(gen_random_uuid()::TEXT), TRUE)
        ORDER BY ordinality)
        FROM jsonb_array_elements(p_template_elements) WITH ORDINALITY AS item(value, ordinality)
    ), '[]'::JSONB)
    ));
    SELECT COALESCE(max(p.page_order), 0)+1 INTO page_position
    FROM photobooks.pages p JOIN account_platform.resources pr ON pr.id = p.id
    WHERE p.book_id = p_book_id AND pr.deleted_at IS NULL;
    page_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (page_id, 'M01', 'page', owner_id, 'standard');
    INSERT INTO photobooks.pages(id, book_id, owner_id, page_order, title, content, access_mode)
    VALUES (page_id, p_book_id, owner_id, page_position, 'Page mới', page_content, 'inherited');
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO event_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.template_add', request_hash, page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.template_add', page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, event_revision,
        'photobook.page.template_added');
    RETURN page_id;
END;
$_$;

CREATE FUNCTION app_internal.link_copied_photobook_slots(
    p_session_hash TEXT,
    p_book UUID,
    p_page UUID,
    p_content JSONB
)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    item JSONB;
    media UUID;
    variant UUID;
    source_owner UUID;
    audience UUID;
BEGIN
    FOR item IN SELECT layer FROM jsonb_array_elements(p_content->'elements') layer
    WHERE layer->>'type' = 'image' AND (p_content->'templateSlotIds') ? (layer->>'id')
    LOOP
        media := (item->>'mediaId')::UUID;
        variant := (item->>'variantId')::UUID;
        SELECT r.owner_id INTO source_owner FROM account_platform.resources r
        JOIN media_library.media_variants v ON v.media_id = r.id AND v.id = variant
        WHERE r.id = media AND r.module = 'M02' AND r.kind = 'media'
            AND r.deleted_at IS NULL
            AND r.access_mode = 'standard' AND v.state = 'ready' AND v.mime_type LIKE 'image/%'
            AND app_internal.can_read_resource(p_session_hash, r.id) FOR SHARE OF r, v;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Copied photo denied' USING ERRCODE = '42501';
        END IF;
        FOR audience IN SELECT owner_id FROM photobooks.photobooks
            WHERE id = p_book UNION
        SELECT g.grantee_id FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        JOIN photobooks.pages p ON p.id = p_page
        WHERE g.resource_id = CASE WHEN p.access_mode = 'private' THEN p.id
            ELSE p_book END
            AND g.role IN ('viewer', 'commenter', 'editor') AND g.revoked_at IS NULL
            AND s.state = 'active'
        LOOP
            IF audience <> source_owner THEN
                PERFORM 1 FROM account_platform.resource_grants g
                JOIN account_platform.couple_spaces s ON s.id = g.space_id
                WHERE g.resource_id = media AND g.grantee_id = audience
                    AND g.revoked_at IS NULL
                    AND g.role IN ('viewer', 'commenter', 'editor')
                    AND s.state = 'active' FOR SHARE OF g, s;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'Copied photo audience denied'
                        USING ERRCODE = '42501';
                END IF;
            END IF;
        END LOOP;
        PERFORM app_internal.register_media_usage_link(
            p_session_hash, gen_random_uuid(), media, variant, 'M01', p_page, (item->>'id')::UUID,
            'photobook_page', TRUE);
    END LOOP;
END;
$$;

CREATE FUNCTION app_internal.rebind_photobook_slots(p_source JSONB, p_copy JSONB)
RETURNS JSONB
LANGUAGE sql IMMUTABLE STRICT
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE WHEN jsonb_typeof(p_source->'templateSlotIds') = 'array'
    THEN jsonb_set(p_copy, '{templateSlotIds}', (
        SELECT COALESCE(jsonb_agg((
        SELECT CASE WHEN count(*) = 1 THEN (p_copy->'elements'->(min(layer.n)::INTEGER-1))->'id' END
        FROM jsonb_array_elements(p_source->'elements') WITH ORDINALITY layer(item, n)
        WHERE layer.item->'id' = slot.item AND jsonb_typeof(slot.item) = 'string'
    ) ORDER BY slot.n), '[]'::JSONB)
        FROM jsonb_array_elements(p_source->'templateSlotIds') WITH ORDINALITY slot(item, n)
    )) ELSE p_copy END
$$;

CREATE FUNCTION app_internal.replace_photobook_slot_photo(
    p_session_hash TEXT,
    p_command UUID,
    p_book UUID,
    p_page UUID,
    p_version BIGINT,
    p_element UUID,
    p_media UUID,
    p_variant UUID,
    p_reverse UUID,
    p_confirmed BOOLEAN,
    p_lease_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    current_session UUID;
    session_expiry TIMESTAMPTZ;
    lease_expiry TIMESTAMPTZ;
    owner_id_value UUID;
    source_owner UUID;
    audience UUID;
    target photobooks.pages%ROWTYPE;
    earlier app_internal.photobook_slot_changes%ROWTYPE;
    receipt app_internal.command_receipts%ROWTYPE;
    replay BOOLEAN;
    fingerprint TEXT;
    old_item JSONB;
    new_item JSONB;
    position_no INTEGER;
    source_media UUID;
    source_variant UUID;
    old_usage UUID;
    book_revision BIGINT;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'Session denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL OR p_book IS NULL OR p_page IS NULL OR p_element IS NULL
        OR p_version IS NULL OR p_version < 1 OR p_confirmed IS DISTINCT
        FROM TRUE
        OR p_lease_hash IS NULL OR p_lease_hash !~ '^[0-9a-f]{64}$'
        OR (p_reverse IS NULL AND (p_media IS NULL OR p_variant IS NULL))
        OR (p_reverse IS NOT NULL AND (p_media IS NOT NULL OR p_variant IS NOT NULL)) THEN
        RAISE EXCEPTION 'Invalid slot command' USING ERRCODE = '22023';
    END IF;
    SELECT id, expires_at INTO current_session, session_expiry FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = actor AND revoked_at IS NULL
        AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Expired session' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(current_session, p_book, p_page,
        p_version,
        p_element, p_media, p_variant, p_reverse, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO receipt FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    replay := FOUND;
    IF replay AND (receipt.module <> 'M01' OR receipt.action <> 'photobook.slot.photo'
        OR receipt.request_hash <> fingerprint) THEN
        RAISE EXCEPTION 'Slot command conflict' USING ERRCODE = '22023';
    END IF;
    IF NOT replay THEN
        SELECT expires_at INTO lease_expiry FROM photobooks.photobook_element_edit_leases
        WHERE page_id = p_page AND element_id = p_element AND actor_id = actor
            AND session_id = current_session AND lease_token_hash = p_lease_hash
            AND expires_at > clock_timestamp() FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Slot lease denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT r.owner_id INTO owner_id_value FROM account_platform.resources r
    WHERE id = p_book AND module = 'M01' AND kind = 'photobook' AND deleted_at IS NULL
        AND access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Book denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM photobooks.photobooks WHERE id = p_book AND status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Draft denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = p_page AND module = 'M01'
        AND kind = 'page' AND deleted_at IS NULL AND access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Page denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO target FROM photobooks.pages WHERE id = p_page AND book_id = p_book FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Page denied' USING ERRCODE = '42501';
    END IF;
    IF actor <> owner_id_value THEN
        PERFORM 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
            = g.space_id
        WHERE g.resource_id = p_book AND g.grantee_id = actor AND g.role = 'editor'
            AND g.revoked_at IS NULL AND s.state = 'active' FOR SHARE OF g, s;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Book editor denied' USING ERRCODE = '42501';
        END IF;
        IF target.access_mode = 'private' THEN
            PERFORM 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s
                ON s.id = g.space_id
            WHERE g.resource_id = p_page AND g.grantee_id = actor AND g.role = 'editor'
                AND g.revoked_at IS NULL AND s.state = 'active' FOR SHARE OF g, s;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'Page editor denied' USING ERRCODE = '42501';
            END IF;
        END IF;
    END IF;
    IF replay THEN
        RETURN receipt.result_ref;
    END IF;
    IF target.version <> p_version THEN
        RAISE EXCEPTION 'Stale page' USING ERRCODE = '40001';
    END IF;
    IF jsonb_typeof(target.content->'templateSlotIds') IS DISTINCT
        FROM 'array'
        OR NOT ((target.content->'templateSlotIds') ? p_element::TEXT)
        OR (SELECT count(*) FROM jsonb_array_elements(target.content->'elements') item
        WHERE item->>'id' = p_element::TEXT) <> 1 THEN
        RAISE EXCEPTION 'Not a template slot' USING ERRCODE = '42501';
    END IF;
    SELECT item, ord-1 INTO old_item, position_no
    FROM jsonb_array_elements(target.content->'elements') WITH ORDINALITY entries(item, ord)
    WHERE item->>'id' = p_element::TEXT;
    IF old_item->>'role' IS DISTINCT FROM 'canvas' OR old_item->>'type' NOT IN ('shape', 'image')
        OR (old_item->>'type' = 'shape' AND old_item->>'shape' IS DISTINCT
        FROM 'rectangle')
        OR old_item->>'locked' = 'true' OR old_item->>'hidden' = 'true' THEN
        RAISE EXCEPTION 'Photo slot denied' USING ERRCODE = '42501';
    END IF;
    IF p_reverse IS NULL THEN
        new_item := (old_item-'shape'-'fillColor') || jsonb_build_object(
            'type', 'image', 'mediaId', p_media, 'variantId', p_variant);
    ELSE
        SELECT * INTO earlier FROM app_internal.photobook_slot_changes
        WHERE command_id = p_reverse AND actor_id = actor AND session_id = current_session
            AND page_id = p_page AND element_id = p_element AND expires_at > clock_timestamp() FOR
            UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Slot change denied' USING ERRCODE = '42501';
        END IF;
        IF earlier.after_value IS DISTINCT FROM old_item THEN
            RAISE EXCEPTION 'Slot has changed' USING ERRCODE = '40001';
        END IF;
        new_item := earlier.before_value;
    END IF;
    IF new_item = old_item THEN
        RAISE EXCEPTION 'Unchanged image' USING ERRCODE = '22023';
    END IF;
    IF new_item->>'type' = 'image' THEN
        source_media := (new_item->>'mediaId')::UUID;
        source_variant := (new_item->>'variantId')::UUID;
        SELECT r.owner_id INTO source_owner FROM account_platform.resources r
        JOIN media_library.media m ON m.id = r.id
        WHERE r.id = source_media AND r.kind = 'media' AND r.module = 'M02'
            AND r.deleted_at IS NULL AND r.access_mode = 'standard'
            AND app_internal.can_read_resource(p_session_hash, r.id) FOR SHARE OF r, m;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Media denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM media_library.media_variants WHERE media_id = source_media
            AND id = source_variant AND state = 'ready' AND mime_type LIKE 'image/%' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Image variant denied' USING ERRCODE = '42501';
        END IF;
        FOR audience IN SELECT owner_id_value UNION
        SELECT g.grantee_id FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = CASE WHEN target.access_mode = 'private' THEN p_page
            ELSE p_book END
            AND g.role IN ('viewer', 'commenter', 'editor') AND g.revoked_at IS NULL
            AND s.state = 'active'
        LOOP
            IF audience <> source_owner THEN
                PERFORM 1 FROM account_platform.resource_grants g
                JOIN account_platform.couple_spaces s ON s.id = g.space_id
                WHERE g.resource_id = source_media AND g.grantee_id = audience
                    AND g.role IN ('viewer', 'commenter', 'editor')
                    AND g.revoked_at IS NULL AND s.state = 'active'
                FOR SHARE OF g, s;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'Media audience denied' USING ERRCODE = '42501';
                END IF;
            END IF;
        END LOOP;
    END IF;
    IF old_item->>'type' = 'image' THEN
        SELECT id INTO old_usage FROM media_library.media_usage_links
        WHERE consumer_module = 'M01' AND consumer_resource_id = p_page
            AND placement_id = p_element
            AND usage_type = 'photobook_page' AND revoked_at IS NULL
            AND media_id = (old_item->>'mediaId')::UUID
            AND variant_id IS NOT DISTINCT FROM (old_item->>'variantId')::UUID FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Missing previous image usage' USING ERRCODE = '40001';
        END IF;
        PERFORM app_internal.revoke_media_usage_link_by_consumer(
            p_session_hash, md5(p_command::TEXT || ':slot-old')::UUID, old_usage, 'M01', p_page,
            p_element, TRUE);
    END IF;
    IF source_media IS NOT NULL THEN
        PERFORM app_internal.register_media_usage_link(
            p_session_hash, md5(p_command::TEXT || ':slot-new')::UUID, source_media, source_variant,
            'M01', p_page, p_element, 'photobook_page', TRUE);
    END IF;
    UPDATE photobooks.pages SET content = jsonb_set(content, ARRAY['elements', position_no::TEXT],
        new_item, FALSE),
        version = version+1, updated_at = clock_timestamp() WHERE id = p_page;
    UPDATE photobooks.photobooks SET version = version+1, updated_at = clock_timestamp()
    WHERE id = p_book RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book, p_page);
    DELETE FROM app_internal.photobook_slot_changes WHERE expires_at <= clock_timestamp()
        OR (actor_id = actor AND command_id = p_reverse);
    INSERT INTO app_internal.photobook_slot_changes(actor_id, session_id, command_id, page_id,
        element_id,
        before_value, after_value, expires_at)
    VALUES (actor, current_session, p_command, p_page, p_element, old_item, new_item,
        clock_timestamp()+INTERVAL '30 minutes');
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.slot.photo', fingerprint, p_page);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.slot.photo', p_page);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book, book_revision,
        'photobook.slot.photo_changed');
    IF session_expiry <= clock_timestamp() OR lease_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'Lease expired during slot update' USING ERRCODE = '42501';
    END IF;
    RETURN p_page;
END;
$_$;

CREATE FUNCTION app_internal.restore_photobook_page_template(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_recovery_id UUID,
    p_expected_book_version BIGINT,
    p_expected_page_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS TABLE(recovery_id UUID, page_version BIGINT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book photobooks.photobooks%ROWTYPE;
    page photobooks.pages%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    book_resource account_platform.resources%ROWTYPE;
    recovery app_internal.photobook_template_recoveries%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    request_hash TEXT;
    next_version BIGINT;
    book_revision BIGINT;
    link record;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_recovery_id IS NULL OR p_expected_book_version IS NULL
        OR p_expected_book_version < 1
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid current Page template recovery request'
            USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    request_hash := encode(sha256(convert_to(jsonb_build_array(
        p_book_id, p_page_id, p_recovery_id, p_expected_book_version, p_expected_page_version,
        p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.template_restore'
            OR prior.request_hash <> request_hash THEN
            RAISE EXCEPTION 'current Page template recovery conflict'
                USING ERRCODE = '22023';
        END IF;
        SELECT r.restored_page_version INTO next_version
        FROM app_internal.photobook_template_recoveries r WHERE r.recovery_id = p_recovery_id;
        RETURN QUERY SELECT p_recovery_id, COALESCE(next_version, p_expected_page_version+1);
        RETURN;
    END IF;
    SELECT r.* INTO book_resource FROM account_platform.resources r
        WHERE r.id = p_book_id
        AND r.module = 'M01' AND r.kind = 'photobook' AND r.deleted_at IS NULL
        AND r.access_mode = 'standard' FOR UPDATE;
    SELECT b.* INTO book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status NOT IN ('archived', 'trashed') FOR UPDATE;
    IF NOT FOUND OR book_resource.id IS NULL OR NOT app_internal.can_read_resource(p_session_hash,
        p_book_id)
        OR (book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    )) THEN
        RAISE EXCEPTION 'current Page template restore denied' USING ERRCODE = '42501';
    END IF;
    IF book.version <> p_expected_book_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;
    SELECT r.* INTO page_resource FROM account_platform.resources r
        WHERE r.id = p_page_id
        AND r.module = 'M01' AND r.kind = 'page' AND r.deleted_at IS NULL
        AND r.access_mode = 'standard' FOR UPDATE;
    SELECT p.* INTO page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND OR page_resource.id IS NULL OR NOT app_internal.can_read_photobook_page(
        p_session_hash, p_book_id, p_page_id)
        OR (page.access_mode = 'private' AND book_resource.owner_id <> actor
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    )) THEN
        RAISE EXCEPTION 'current Page template restore denied' USING ERRCODE = '42501';
    END IF;
    IF page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale current Page version' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO recovery FROM app_internal.photobook_template_recoveries r
    WHERE r.recovery_id = p_recovery_id AND r.book_id = p_book_id AND r.page_id = p_page_id
        AND r.restored_at IS NULL AND r.expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'current Page template recovery expired' USING ERRCODE = '42501';
    END IF;

    UPDATE media_library.media_usage_links SET revoked_at = clock_timestamp(), revoked_by = actor
    WHERE consumer_module = 'M01' AND consumer_resource_id = p_page_id
        AND revoked_at IS NULL;
    FOR link IN SELECT * FROM jsonb_to_recordset(recovery.prior_media_usage_links)
    AS saved("mediaId" UUID, "variantId" UUID, "placementId" UUID, "usageType" TEXT)
    LOOP
        PERFORM app_internal.register_media_usage_link(
            p_session_hash, gen_random_uuid(), link."mediaId", link."variantId",
            'M01', p_page_id, link."placementId", link."usageType", TRUE
        );
    END LOOP;
    UPDATE photobooks.pages SET content = recovery.prior_content, updated_at = clock_timestamp(),
        version = version+1
    WHERE id = p_page_id RETURNING version INTO next_version;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    UPDATE app_internal.photobook_template_recoveries AS r
    SET restored_at = clock_timestamp(), restored_by = actor, restored_page_version = next_version
    WHERE r.recovery_id = p_recovery_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.template_restore', request_hash, p_recovery_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.template_restore', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.template.restored');
    RETURN QUERY SELECT p_recovery_id, next_version;
END;
$$;

CREATE FUNCTION app_internal.with_photobook_template_slots(p_content JSONB)
RETURNS JSONB
LANGUAGE sql IMMUTABLE STRICT
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT p_content || jsonb_build_object('templateSlotIds',
        COALESCE(jsonb_agg(item->'id' ORDER BY ordinal), '[]'::JSONB))
    FROM jsonb_array_elements(p_content->'elements') WITH ORDINALITY AS items(item, ordinal)
$$;
