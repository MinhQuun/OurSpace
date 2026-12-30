-- Photobooks / Canvas

CREATE FUNCTION app_internal.add_photobook_canvas_shape(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_shape TEXT,
    p_fill_color TEXT,
    p_border_color TEXT,
    p_border_width INTEGER,
    p_opacity DOUBLE PRECISION,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_shape IS NULL OR p_shape NOT IN ('rectangle', 'ellipse')
        OR p_fill_color IS NULL OR p_fill_color !~ '^#[0-9A-Fa-f]{6}$'
        OR p_border_color IS NULL OR p_border_color !~ '^#[0-9A-Fa-f]{6}$'
        OR p_border_width IS NULL OR p_border_width NOT BETWEEN 0 AND 24
        OR p_opacity IS NULL OR p_opacity NOT BETWEEN 0 AND 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook shape request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_element_id, p_shape, upper(p_fill_color), upper(p_border_color),
        p_border_width, p_opacity, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.canvas_shape.add'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook shape command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook shape denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook shape denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook shape denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook shape denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook shape denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook shape denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(elements) AS item(value)
        WHERE value->>'id' = p_element_id::TEXT) THEN
        RAISE EXCEPTION 'photobook shape element already exists' USING ERRCODE = '22023';
    END IF;
    updated_elements := elements || jsonb_build_array(jsonb_build_object(
        'id', p_element_id, 'type', 'shape', 'role', 'canvas', 'shape', p_shape,
        'fillColor', upper(p_fill_color), 'borderColor', upper(p_border_color),
        'borderWidth', p_border_width, 'opacity', p_opacity,
        'layout', jsonb_build_object('x', 0.32, 'y', 0.34, 'width', 0.36, 'height', 0.24),
        'rotation', 0));

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.canvas_shape.add', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.canvas_shape.add', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.canvas.shape_added');
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.add_photobook_page_sticker(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_emoji TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_emoji IS NULL OR p_emoji NOT IN ('❤️', '✨', '🌸', '🌙', '☀️', '🎈', '🌿', '⭐')
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook sticker request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_element_id, p_emoji, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.sticker_add'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook sticker command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(elements) AS item(value)
        WHERE value->>'id' = p_element_id::TEXT) THEN
        RAISE EXCEPTION 'photobook sticker element already exists'
            USING ERRCODE = '22023';
    END IF;
    updated_elements := elements || jsonb_build_array(jsonb_build_object(
        'id', p_element_id, 'type', 'sticker', 'emoji', p_emoji,
        'layout', jsonb_build_object('x', 0.43, 'y', 0.38, 'width', 0.14, 'height', 0.14),
        'rotation', 0));

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.sticker_add', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.sticker_add', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.sticker_added');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.add_photobook_page_text_element(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_text TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_text IS NULL OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook text element request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_element_id, p_text, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.text_element_add'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook text element command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook text element denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook text element denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook text element denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook text element denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook text element denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook text element denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(elements) AS item(value)
        WHERE value->>'id' = p_element_id::TEXT) THEN
        RAISE EXCEPTION 'photobook text element already exists' USING ERRCODE = '22023';
    END IF;
    updated_elements := elements || jsonb_build_array(jsonb_build_object(
        'id', p_element_id, 'type', 'text', 'text', p_text, 'role', 'canvas',
        'layout', jsonb_build_object('x', 0.12, 'y', 0.18, 'width', 0.76, 'height', 0.2),
        'rotation', 0));

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.text_element_add', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.text_element_add', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.text_element_added');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.copy_photobook_canvas_element(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_source_book_id UUID,
    p_source_page_id UUID,
    p_source_element_id UUID,
    p_expected_source_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_session_expiry TIMESTAMPTZ;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_replay BOOLEAN;
    v_fingerprint TEXT;
    v_page photobooks.pages%ROWTYPE;
    v_source photobooks.pages%ROWTYPE;
    v_book photobooks.photobooks%ROWTYPE;
    v_resource account_platform.resources%ROWTYPE;
    v_source_resource account_platform.resources%ROWTYPE;
    v_element JSONB;
    v_elements JSONB;
    v_count INTEGER;
    v_source_index INTEGER;
    v_media UUID;
    v_variant UUID;
    v_media_owner UUID;
    v_revision BIGINT;
BEGIN
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'copy denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_element_id IS NULL
        OR p_source_book_id IS NULL OR p_source_page_id IS NULL OR p_source_element_id IS NULL
        OR p_element_id = p_source_element_id
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_expected_source_version IS NULL OR p_expected_source_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid copy' USING ERRCODE = '22023';
    END IF;
    SELECT expires_at INTO v_session_expiry FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor AND revoked_at IS NULL
        AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::TEXT || ':' || p_command::TEXT, 0));
    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_book_id, p_page_id, p_expected_page_version, p_element_id, p_source_book_id,
        p_source_page_id, p_source_element_id, p_expected_source_version, p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    v_replay := FOUND;
    IF v_replay AND (v_prior.module <> 'M01' OR v_prior.action <> 'photobook.canvas_element.copy'
        OR v_prior.request_hash <> v_fingerprint) THEN
        RAISE EXCEPTION 'copy command conflict' USING ERRCODE = '22023';
    END IF;

    -- Deterministic ordering also covers simultaneous opposite-direction copies.
    PERFORM 1 FROM account_platform.resources WHERE id IN (p_book_id, p_source_book_id)
    ORDER BY id FOR UPDATE;
    PERFORM 1 FROM photobooks.photobooks WHERE id IN (p_book_id, p_source_book_id)
    ORDER BY id FOR UPDATE;
    PERFORM 1 FROM account_platform.resources WHERE id IN (p_page_id, p_source_page_id)
    ORDER BY id FOR UPDATE;
    PERFORM 1 FROM photobooks.pages WHERE id IN (p_page_id, p_source_page_id)
    ORDER BY id FOR UPDATE;
    SELECT * INTO v_resource FROM account_platform.resources WHERE id = p_book_id
        AND module = 'M01' AND kind = 'photobook' AND deleted_at IS NULL
        AND access_mode = 'standard';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy destination denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_source_resource FROM account_platform.resources
        WHERE id = p_source_book_id
        AND module = 'M01' AND kind = 'photobook' AND deleted_at IS NULL
        AND access_mode = 'standard';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy source denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_book FROM photobooks.photobooks WHERE id = p_book_id
        AND status IN ('draft', 'published');
    IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM photobooks.photobooks
        WHERE id = p_source_book_id AND status IN ('draft', 'published')) THEN
        RAISE EXCEPTION 'copy book denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO v_page FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
    WHERE p.id = p_page_id AND p.book_id = p_book_id AND r.deleted_at IS NULL
        AND r.module = 'M01' AND r.kind = 'page' AND r.access_mode = 'standard';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy destination denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO v_source FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
    WHERE p.id = p_source_page_id AND p.book_id = p_source_book_id
        AND r.deleted_at IS NULL
        AND r.module = 'M01' AND r.kind = 'page' AND r.access_mode = 'standard';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy source denied' USING ERRCODE = '42501';
    END IF;
    -- Draft source content is available only to its current Owner/Editor.
    IF EXISTS (
        SELECT 1 FROM (VALUES
        (p_book_id, p_page_id, v_resource.owner_id, v_page.access_mode),
        (p_source_book_id, p_source_page_id, v_source_resource.owner_id, v_source.access_mode)
    ) scope(book_id, page_id, owner_id, page_access)
        WHERE scope.owner_id <> v_actor AND (
        NOT EXISTS (SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = scope.book_id AND g.grantee_id = v_actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active')
        OR (scope.page_access = 'private' AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = scope.page_id AND g.grantee_id = v_actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'))
    )
    ) THEN
        RAISE EXCEPTION 'copy access denied' USING ERRCODE = '42501';
    END IF;

    IF v_replay THEN
        SELECT element_payload INTO v_element FROM photobooks.canvas_element_copies
        WHERE command_id = p_command AND actor_id = v_actor;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'copy receipt unavailable' USING ERRCODE = '42501';
        END IF;
    ELSE
        IF v_source.version <> p_expected_source_version OR v_page.version <>
            p_expected_page_version THEN
            RAISE EXCEPTION 'stale copy version' USING ERRCODE = '40001';
        END IF;
        IF jsonb_typeof(v_source.content->'elements') IS DISTINCT FROM 'array' THEN
            RAISE EXCEPTION 'invalid copy source' USING ERRCODE = '22023';
        END IF;
        SELECT count(*) INTO v_count FROM jsonb_array_elements(v_source.content->'elements') item
        WHERE item->>'id' = p_source_element_id::TEXT;
        IF v_count <> 1 THEN
            RAISE EXCEPTION 'copy source unavailable' USING ERRCODE = '42501';
        END IF;
        SELECT item, (position-1)::INTEGER INTO v_element, v_source_index
        FROM jsonb_array_elements(v_source.content->'elements') WITH ORDINALITY AS source(item,
            position)
        WHERE item->>'id' = p_source_element_id::TEXT;
        IF v_element->>'type' IS NULL OR v_element->>'type' NOT IN ('text', 'image', 'sticker',
            'shape') THEN
            RAISE EXCEPTION 'unsupported copy source' USING ERRCODE = '22023';
        END IF;
        -- Match getPhotobookCanvasElements: fallback positions depend on source index.
        -- Materialize effective geometry so inserting at a new index cannot move it.
        IF jsonb_typeof(v_element->'layout') IS DISTINCT FROM 'object'
            OR EXISTS (
            SELECT 1 FROM unnest(ARRAY['x', 'y', 'width', 'height']) coordinate
            WHERE jsonb_typeof(v_element->'layout'->coordinate) IS DISTINCT
            FROM 'number'
        ) THEN
            v_element := v_element || jsonb_build_object('layout',
                CASE v_element->>'type'
                WHEN 'text' THEN jsonb_build_object('x', 0.08, 'y', 0.08+LEAST(v_source_index, 3)*
                0.16, 'width', 0.84, 'height', 0.16)
                WHEN 'image' THEN jsonb_build_object('x', 0.1+(v_source_index%2)*0.06, 'y', 0.32+
                LEAST(v_source_index, 3)*0.05, 'width', 0.78, 'height', 0.52)
                WHEN 'sticker' THEN jsonb_build_object('x', 0.82, 'y', 0.03, 'width', 0.13, 'height',
                0.13)
                WHEN 'shape' THEN jsonb_build_object('x', 0.32, 'y', 0.34, 'width', 0.36, 'height',
                0.24)
                END);
        END IF;
        -- New text is an independent canvas box, never the source Page's live text slot.
        v_element := v_element || jsonb_build_object('id', p_element_id, 'role', 'canvas');
    END IF;

    IF v_element->>'type' = 'image' THEN
        v_media := (v_element->>'mediaId')::UUID;
        v_variant := (v_element->>'variantId')::UUID;
        SELECT r.owner_id INTO v_media_owner FROM account_platform.resources r
        JOIN media_library.media m ON m.id = r.id
        WHERE r.id = v_media AND r.module = 'M02' AND r.kind = 'media'
            AND r.deleted_at IS NULL AND r.access_mode = 'standard'
            AND app_internal.can_read_resource(p_session_hash, r.id) FOR SHARE OF r;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'copy media denied' USING ERRCODE = '42501';
        END IF;
        IF v_variant IS NOT NULL THEN
            PERFORM 1 FROM media_library.media_variants WHERE id = v_variant
                AND media_id = v_media
                AND state = 'ready' FOR SHARE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'copy variant unavailable' USING ERRCODE = '42501';
            END IF;
        END IF;
        -- Include the destination owner, even when only an Editor is inserting.
        IF EXISTS (
            SELECT 1 FROM (
            SELECT v_resource.owner_id AS id
            UNION SELECT g.grantee_id FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            WHERE g.resource_id = CASE WHEN v_page.access_mode = 'private' THEN p_page_id
            ELSE p_book_id END
            AND g.role IN ('viewer', 'commenter', 'editor') AND g.revoked_at IS NULL
            AND s.state = 'active'
        ) audience
            WHERE audience.id <> v_media_owner AND NOT EXISTS (
            SELECT 1 FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            WHERE g.resource_id = v_media AND g.grantee_id = audience.id
            AND g.role IN ('viewer', 'commenter', 'editor') AND g.revoked_at IS NULL
            AND s.state = 'active'
        )
        ) THEN
            RAISE EXCEPTION 'copy media audience denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF v_session_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'copy session expired' USING ERRCODE = '42501';
    END IF;
    IF v_replay THEN
        RETURN v_prior.result_ref;
    END IF;
    v_elements := COALESCE(v_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(v_elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid copy destination' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_elements) item
        WHERE item->>'id' = p_element_id::TEXT)
        OR EXISTS (SELECT 1 FROM photobooks.canvas_element_copies WHERE page_id = p_page_id
        AND element_id = p_element_id) THEN
        RAISE EXCEPTION 'copy target already exists' USING ERRCODE = '40001';
    END IF;
    IF v_media IS NOT NULL THEN
        PERFORM app_internal.register_media_usage_link(p_session_hash,
            md5(p_command::TEXT || ':m02-canvas-copy')::UUID, v_media, v_variant, 'M01', p_page_id,
            p_element_id, 'photobook_page', TRUE);
    END IF;
    UPDATE photobooks.pages SET content = jsonb_set(content, '{elements}', v_elements ||
        jsonb_build_array(v_element)),
        version = version+1, updated_at = clock_timestamp() WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET status = 'draft', version = version+1, updated_at =
        clock_timestamp()
    WHERE id = p_book_id RETURNING version INTO v_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO photobooks.canvas_element_copies(command_id, actor_id, source_book_id,
        source_page_id,
        source_element_id, book_id, page_id, element_id, element_payload)
    VALUES (p_command, v_actor, p_source_book_id, p_source_page_id, p_source_element_id,
        p_book_id, p_page_id, p_element_id, v_element);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M01', 'photobook.canvas_element.copy', v_fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M01', 'photobook.canvas_element.copy', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M01', p_book_id, v_revision,
        'photobook.canvas.element_copied');
    IF v_session_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'copy session expired' USING ERRCODE = '42501';
    END IF;
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.delete_photobook_canvas_element(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    element JSONB;
    element_ordinal BIGINT;
    element_count INTEGER;
    updated_elements JSONB;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook canvas deletion' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_element_id, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.canvas_element.delete'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook canvas deletion command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    DELETE FROM app_internal.photobook_canvas_element_recovery WHERE expires_at <= clock_timestamp();
    SELECT r.* INTO book_resource FROM account_platform.resources r
        WHERE r.id = p_book_id AND r.module = 'M01'
        AND r.kind = 'photobook' AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE = '42501';
    END IF;
    SELECT r.* INTO page_resource FROM account_platform.resources r
        WHERE r.id = p_page_id AND r.module = 'M01'
        AND r.kind = 'page' AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;
    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    SELECT count(*)::INTEGER INTO element_count FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id' = p_element_id::TEXT;
    IF element_count <> 1 THEN
        RAISE EXCEPTION 'photobook canvas element unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT value, ordinality INTO element, element_ordinal FROM jsonb_array_elements(elements) WITH
        ORDINALITY
    AS item(value, ordinality) WHERE value->>'id' = p_element_id::TEXT;
    IF (element->>'type' NOT IN ('text', 'sticker', 'shape'))
        OR (element->>'type' = 'text' AND element->>'role' IS DISTINCT
        FROM 'canvas')
        OR (element->>'type' = 'sticker' AND element->>'role' IS NOT NULL
        AND element->>'role' <> 'canvas')
        OR (element->>'type' = 'shape' AND element->>'role' IS DISTINCT
        FROM 'canvas') THEN
        RAISE EXCEPTION 'photobook canvas element unavailable' USING ERRCODE = '42501';
    END IF;
    IF element->>'locked' = 'true' THEN
        RAISE EXCEPTION 'photobook canvas element locked' USING ERRCODE = '42501';
    END IF;
    INSERT INTO app_internal.photobook_canvas_element_recovery
    (delete_command_id, actor_id, book_id, page_id, element_id, element_payload, element_ordinal,
        expires_at)
    VALUES (p_command, actor, p_book_id, p_page_id, p_element_id, element, element_ordinal,
        clock_timestamp()+INTERVAL '30 minutes');
    SELECT COALESCE(jsonb_agg(value ORDER BY ordinality), '[]'::JSONB) INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value, ordinality)
    WHERE ordinality <> element_ordinal;
    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
        WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.canvas_element.delete', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.canvas_element.delete',
        p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.canvas_element_deleted');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.delete_photobook_canvas_element(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_confirmed BOOLEAN,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session_id UUID;
    v_receipt app_internal.command_receipts%ROWTYPE;
    v_lease_expires TIMESTAMPTZ;
    v_result UUID;
BEGIN
    IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$'
        OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_element_id IS NULL THEN
        RAISE EXCEPTION 'invalid photobook canvas delete lease request'
            USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'photobook canvas delete lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT s.id INTO v_session_id FROM account_platform.sessions s
    WHERE s.token_hash = p_session_hash AND s.account_id = v_actor
        AND s.revoked_at IS NULL AND s.expires_at > clock_timestamp() FOR SHARE;
    IF v_session_id IS NULL THEN
        RAISE EXCEPTION 'photobook canvas delete lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_receipt FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        RETURN app_internal.delete_photobook_canvas_element(
            p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version, p_element_id,
            p_confirmed
        );
    END IF;
    SELECT lease.expires_at INTO v_lease_expires FROM photobooks.photobook_element_edit_leases lease
    WHERE lease.page_id = p_page_id AND lease.element_id = p_element_id
        AND lease.actor_id = v_actor AND lease.session_id = v_session_id
        AND lease.lease_token_hash = p_lease_token_hash AND lease.expires_at > clock_timestamp()
    FOR UPDATE;
    IF v_lease_expires IS NULL THEN
        RAISE EXCEPTION 'photobook canvas delete lease denied' USING ERRCODE = '42501';
    END IF;
    v_result := app_internal.delete_photobook_canvas_element(
        p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version, p_element_id,
        p_confirmed
    );
    IF v_lease_expires <= clock_timestamp() THEN
        RAISE EXCEPTION 'photobook canvas delete lease expired during write'
            USING ERRCODE = '42501';
    END IF;
    DELETE FROM photobooks.photobook_element_edit_leases lease
    WHERE lease.page_id = p_page_id AND lease.element_id = p_element_id
        AND lease.actor_id = v_actor AND lease.session_id = v_session_id
        AND lease.lease_token_hash = p_lease_token_hash;
    RETURN v_result;
END;
$_$;

CREATE FUNCTION app_internal.edit_photobook_canvas_text(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_text TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    target_count INTEGER;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_text IS NULL OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook canvas text request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_element_id, p_text, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.canvas_text.edit'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook canvas text command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas text denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas text denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook canvas text denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas text denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas text denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook canvas text denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    SELECT count(*)::INTEGER INTO target_count
    FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id' = p_element_id::TEXT AND value->>'type' = 'text'
        AND value->>'role' = 'canvas' AND COALESCE(value->>'locked', 'false') <> 'true';
    IF target_count <> 1 THEN
        RAISE EXCEPTION 'photobook canvas text unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(CASE WHEN value->>'id' = p_element_id::TEXT
        THEN jsonb_set(value, '{text}', to_jsonb(p_text), TRUE) ELSE value END
        ORDER BY ord), '[]'::JSONB)
    INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value, ord);

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.canvas_text.edit', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.canvas_text.edit', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.canvas_text.edited');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.edit_photobook_canvas_text(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_text TEXT,
    p_confirmed BOOLEAN,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session UUID;
    v_expiry TIMESTAMPTZ;
BEGIN
    IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid canvas lease' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT id INTO v_session FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = v_actor AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF v_session IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM app_internal.command_receipts
        WHERE actor_id = v_actor AND command_id = p_command) THEN
        RETURN app_internal.edit_photobook_canvas_text(
            p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
            p_element_id, p_text, p_confirmed
        );
    END IF;
    SELECT expires_at INTO v_expiry FROM photobooks.photobook_element_edit_leases
    WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
        AND session_id = v_session AND lease_token_hash = p_lease_token_hash
        AND expires_at > clock_timestamp() FOR UPDATE;
    IF v_expiry IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.edit_photobook_canvas_text(
        p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
        p_element_id, p_text, p_confirmed
    );
    IF v_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'canvas lease expired' USING ERRCODE = '42501';
    END IF;
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.edit_photobook_canvas_typography(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_font_family TEXT,
    p_font_size INTEGER,
    p_color TEXT,
    p_text_align TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    target_count INTEGER;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_font_family IS NULL OR p_font_family NOT IN ('Arial', 'Georgia', 'Trebuchet MS',
        'Courier New')
        OR p_font_size IS NULL OR p_font_size NOT BETWEEN 8 AND 96
        OR p_color IS NULL OR p_color !~ '^#[0-9A-Fa-f]{6}$'
        OR p_text_align IS NULL OR p_text_align NOT IN ('left', 'center', 'right', 'justify')
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook canvas typography request'
            USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_element_id, p_font_family, p_font_size, p_color, p_text_align,
        p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.canvas_typography.edit'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook canvas typography command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas typography denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas typography denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook canvas typography denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas typography denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas typography denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook canvas typography denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    SELECT count(*)::INTEGER INTO target_count FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id' = p_element_id::TEXT AND value->>'type' = 'text'
        AND value->>'role' = 'canvas' AND COALESCE(value->>'locked', 'false') <> 'true';
    IF target_count <> 1 THEN
        RAISE EXCEPTION 'photobook canvas typography unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(CASE WHEN value->>'id' = p_element_id::TEXT THEN
        jsonb_set(value, '{typography}', COALESCE(value->'typography', '{}'::JSONB) ||
        jsonb_build_object(
        'fontFamily', p_font_family, 'fontSize', p_font_size, 'color', upper(p_color), 'textAlign',
        p_text_align
    ), TRUE) ELSE value END ORDER BY ord), '[]'::JSONB)
    INTO updated_elements FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value, ord);

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.canvas_typography.edit', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.canvas_typography.edit',
        p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.canvas.typography_edited');
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.edit_photobook_canvas_typography(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_font_family TEXT,
    p_font_size INTEGER,
    p_color TEXT,
    p_text_align TEXT,
    p_confirmed BOOLEAN,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session UUID;
    v_expiry TIMESTAMPTZ;
BEGIN
    IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid canvas lease' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT id INTO v_session FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = v_actor AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF v_session IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM app_internal.command_receipts
        WHERE actor_id = v_actor AND command_id = p_command) THEN
        RETURN app_internal.edit_photobook_canvas_typography(
            p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
            p_element_id, p_font_family, p_font_size, p_color, p_text_align, p_confirmed
        );
    END IF;
    SELECT expires_at INTO v_expiry FROM photobooks.photobook_element_edit_leases
    WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
        AND session_id = v_session AND lease_token_hash = p_lease_token_hash
        AND expires_at > clock_timestamp() FOR UPDATE;
    IF v_expiry IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.edit_photobook_canvas_typography(
        p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
        p_element_id, p_font_family, p_font_size, p_color, p_text_align, p_confirmed
    );
    IF v_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'canvas lease expired' USING ERRCODE = '42501';
    END IF;
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.enforce_photobook_locked_elements()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    old_item record;
    new_element JSONB;
    new_ordinal BIGINT;
    expected_ordinal BIGINT;
    new_count INTEGER;
    item record;
BEGIN
    IF jsonb_typeof(COALESCE(NEW.content->'elements', '[]'::JSONB)) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    FOR item IN SELECT value FROM jsonb_array_elements(COALESCE(NEW.content->'elements', '[]'::JSONB))
        AS element(value)
    LOOP
        IF (item.value ? 'hidden' AND jsonb_typeof(item.value->'hidden') <> 'boolean')
            OR (item.value ? 'locked' AND jsonb_typeof(item.value->'locked') <> 'boolean') THEN
            RAISE EXCEPTION 'invalid photobook element state' USING ERRCODE = '22023';
        END IF;
    END LOOP;
    FOR old_item IN
    SELECT value, ordinality FROM jsonb_array_elements(COALESCE(OLD.content->'elements', '[]'::JSONB))
    WITH ORDINALITY AS element(value, ordinality) WHERE value->>'locked' = 'true'
    LOOP
        SELECT count(*)::INTEGER, min(ordinality)::BIGINT, (array_agg(value
            ORDER BY ordinality))[1]
        INTO new_count, new_ordinal, new_element
        FROM jsonb_array_elements(COALESCE(NEW.content->'elements', '[]'::JSONB))
        WITH ORDINALITY AS element(value, ordinality) WHERE value->>'id' = old_item.value->>'id';
        SELECT count(*)::BIGINT+1 + (
            SELECT count(*)::BIGINT FROM photobooks.canvas_element_copies copied
            WHERE copied.page_id = OLD.id AND NOT copied.is_present
            AND copied.restore_ordinal <= old_item.ordinality
            AND EXISTS (SELECT 1 FROM jsonb_array_elements(NEW.content->'elements') restored(value)
            WHERE restored.value = copied.element_payload)
        ) + (
            SELECT count(*)::BIGINT FROM app_internal.photobook_canvas_element_recovery recovery
            WHERE recovery.page_id = OLD.id AND recovery.expires_at > clock_timestamp()
            AND recovery.element_ordinal < old_item.ordinality
            AND EXISTS (SELECT 1 FROM jsonb_array_elements(COALESCE(NEW.content->'elements', '[]'::JSONB))
            AS restored(value)
            WHERE restored.value->>'id' = recovery.element_id::TEXT)
        ) INTO expected_ordinal
        FROM jsonb_array_elements(COALESCE(OLD.content->'elements', '[]'::JSONB))
        WITH ORDINALITY AS old_element(value, ordinality)
        WHERE old_element.ordinality < old_item.ordinality
            AND EXISTS (SELECT 1 FROM jsonb_array_elements(COALESCE(NEW.content->'elements', '[]'::JSONB))
            AS current(value)
            WHERE current.value->>'id' = old_element.value->>'id');
        IF new_count <> 1 OR new_ordinal <> expected_ordinal
            OR (old_item.value-'locked'-'hidden') IS DISTINCT FROM (new_element-'locked'-'hidden')
            THEN
            RAISE EXCEPTION 'photobook element is locked' USING ERRCODE = '42501';
        END IF;
    END LOOP;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.invalidate_canvas_text()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    DELETE FROM photobooks.canvas_text_documents d
    WHERE d.page_id = NEW.id AND (
        NEW.collaboration_generation <> OLD.collaboration_generation
        OR NOT EXISTS (
        SELECT FROM jsonb_array_elements(NEW.content->'elements') e
        WHERE e->>'id' = d.element_id::TEXT AND e->>'type' = 'text'
        AND e->>'role' = 'canvas'
        AND e->>'locked' IS DISTINCT FROM 'true' AND e->>'text' = d.materialized
    )
    );
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.open_canvas_text(
    p_session TEXT,
    p_book UUID,
    p_page UUID,
    p_generation BIGINT,
    p_element UUID
)
RETURNS TABLE(
    epoch UUID,
    revision BIGINT,
    MATERIALIZED TEXT,
    state_bytes BYTEA,
    page_version BIGINT
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_text TEXT;
BEGIN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_book::TEXT || ':' || p_page::TEXT, 0));
    IF p_generation IS NULL OR p_generation IS DISTINCT FROM
    app_internal.read_photobook_collaboration_generation(p_session, p_book, p_page) THEN
        RAISE EXCEPTION 'canvas unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT p.version, e->>'text' INTO page_version, v_text
    FROM photobooks.pages p CROSS JOIN LATERAL jsonb_array_elements(p.content->'elements') e
    WHERE p.id = p_page AND p.book_id = p_book AND p.collaboration_generation = p_generation
        AND e->>'id' = p_element::TEXT AND e->>'type' = 'text' AND e->>'role' = 'canvas'
        AND e->>'locked' IS DISTINCT FROM 'true' AND jsonb_typeof(e->'text') = 'string'
    FOR SHARE OF p;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'canvas unavailable' USING ERRCODE = '42501';
    END IF;
    INSERT INTO photobooks.canvas_text_documents(page_id, element_id, MATERIALIZED)
    VALUES (p_page, p_element, v_text) ON CONFLICT DO NOTHING;
    RETURN QUERY SELECT d.epoch, d.revision, d.materialized, d.state_bytes, page_version
    FROM photobooks.canvas_text_documents d WHERE d.page_id = p_page
        AND d.element_id = p_element
        AND d.materialized = v_text;
END;
$$;

CREATE FUNCTION app_internal.replace_photobook_page_sticker(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_emoji TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource record;
    current_book record;
    page_resource record;
    current_page record;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    book_revision BIGINT;
    match_count INTEGER;
    element_id_count INTEGER;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_emoji IS NULL OR p_emoji NOT IN ('❤️', '✨', '🌸', '🌙', '☀️', '🎈', '🌿', '⭐')
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook sticker request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_element_id, p_emoji, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.sticker_replace'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook sticker command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_memberships m ON m.space_id = g.space_id
        AND m.account_id = g.grantee_id
        JOIN account_platform.accounts a ON a.id = m.account_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND a.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_memberships m ON m.space_id = g.space_id
        AND m.account_id = g.grantee_id
        JOIN account_platform.accounts a ON a.id = m.account_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND a.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    SELECT count(*) FILTER (WHERE item.value->>'type' = 'sticker'), count(*)
    INTO match_count, element_id_count
    FROM jsonb_array_elements(elements) item(value)
    WHERE item.value->>'id' = p_element_id::TEXT;
    IF match_count <> 1 OR element_id_count <> 1 THEN
        RAISE EXCEPTION 'photobook sticker unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(CASE WHEN item.value->>'id' = p_element_id::TEXT
        THEN jsonb_set(item.value, '{emoji}', to_jsonb(p_emoji), TRUE)
        ELSE item.value END ORDER BY item.ordinal), '[]'::JSONB)
    INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY item(value, ordinal);

    UPDATE photobooks.pages SET content = jsonb_set(COALESCE(current_page.content, '{}'::JSONB),
        '{elements}', updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.sticker_replace', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.sticker_replace', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.sticker_replaced');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.restore_photobook_canvas_element(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_delete_command_id UUID,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    recovery app_internal.photobook_canvas_element_recovery%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    book_revision BIGINT;
    element_count INTEGER;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_delete_command_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook canvas restore' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version,
        p_delete_command_id, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.canvas_element.restore'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook canvas restore command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    DELETE FROM app_internal.photobook_canvas_element_recovery WHERE expires_at <= clock_timestamp();
    SELECT r.* INTO book_resource FROM account_platform.resources r
        WHERE r.id = p_book_id AND r.module = 'M01'
        AND r.kind = 'photobook' AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE = '42501';
    END IF;
    SELECT r.* INTO page_resource FROM account_platform.resources r
        WHERE r.id = p_page_id AND r.module = 'M01'
        AND r.kind = 'page' AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO recovery FROM app_internal.photobook_canvas_element_recovery r
    WHERE r.delete_command_id = p_delete_command_id AND r.actor_id = actor
        AND r.book_id = p_book_id
        AND r.page_id = p_page_id AND r.expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook canvas restore expired' USING ERRCODE = '42501';
    END IF;
    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    SELECT count(*)::INTEGER INTO element_count FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id' = recovery.element_id::TEXT;
    IF element_count <> 0 THEN
        RAISE EXCEPTION 'photobook canvas element already exists' USING ERRCODE = '40001';
    END IF;
    IF recovery.element_payload->>'type' = 'image' THEN
        DECLARE
            v_media UUID := (recovery.element_payload->>'mediaId')::UUID;
            v_variant UUID := (recovery.element_payload->>'variantId')::UUID;
            v_owner UUID;
            v_audience UUID;
            BEGIN
                SELECT r.owner_id INTO v_owner
                FROM account_platform.resources r JOIN media_library.media m ON m.id = r.id
                WHERE r.id = v_media AND r.module = 'M02' AND r.kind = 'media'
                    AND r.deleted_at IS NULL AND r.access_mode = 'standard'
                    AND app_internal.can_read_resource(p_session_hash, r.id)
                FOR SHARE OF r, m;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'Image recovery denied' USING ERRCODE = '42501';
                END IF;
                IF v_variant IS NOT NULL THEN
                    PERFORM 1 FROM media_library.media_variants
                    WHERE id = v_variant AND media_id = v_media AND state = 'ready' FOR SHARE;
                    IF NOT FOUND THEN
                        RAISE EXCEPTION 'Image variant unavailable'
                            USING ERRCODE = '42501';
                    END IF;
                END IF;

                -- Never widen the source ACL as a side effect of Undo.
                FOR v_audience IN
                SELECT book_resource.owner_id
                UNION SELECT g.grantee_id FROM account_platform.resource_grants g
                JOIN account_platform.couple_spaces s ON s.id = g.space_id
                WHERE g.resource_id = CASE WHEN current_page.access_mode = 'private' THEN p_page_id
                    ELSE p_book_id END
                    AND g.role IN ('viewer', 'commenter', 'editor')
                    AND g.revoked_at IS NULL AND s.state = 'active'
                LOOP
                    IF v_audience <> v_owner THEN
                        PERFORM 1 FROM account_platform.resource_grants g
                        JOIN account_platform.couple_spaces s ON s.id = g.space_id
                        WHERE g.resource_id = v_media AND g.grantee_id = v_audience
                            AND g.role IN ('viewer', 'commenter', 'editor')
                            AND g.revoked_at IS NULL AND s.state = 'active'
                        FOR SHARE OF g, s;
                        IF NOT FOUND THEN
                            RAISE EXCEPTION 'Image audience denied'
                                USING ERRCODE = '42501';
                        END IF;
                    END IF;
                END LOOP;
                PERFORM app_internal.register_media_usage_link(
                    p_session_hash, md5(p_command::TEXT || ':m02-photobook-image-restore')::UUID,
                    v_media, v_variant, 'M01', p_page_id, recovery.element_id, 'photobook_page',
                    TRUE
                );
            END;
        END IF;
        SELECT COALESCE(jsonb_agg(value ORDER BY position), '[]'::JSONB) INTO updated_elements
        FROM (SELECT value, ordinality+CASE WHEN ordinality >= recovery.element_ordinal THEN 1
            ELSE 0 END AS position
            FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value, ordinality)
            UNION ALL SELECT recovery.element_payload, recovery.element_ordinal) AS merged;
        UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
            updated_elements, TRUE),
            updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
        UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
            WHERE id = p_book_id RETURNING version INTO book_revision;
        UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
        DELETE FROM app_internal.photobook_canvas_element_recovery
            WHERE delete_command_id = p_delete_command_id;
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (actor, p_command, 'M01', 'photobook.page.canvas_element.restore', fingerprint,
            p_page_id);
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.canvas_element.restore',
            p_page_id);
        INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
            source_revision, event_type)
        VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
            'photobook.page.canvas_element_restored');
        RETURN p_page_id;
    END;
$$;

CREATE FUNCTION app_internal.restore_photobook_canvas_element(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_delete_command_id UUID,
    p_confirmed BOOLEAN,
    p_element_id UUID,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session_id UUID;
    v_receipt app_internal.command_receipts%ROWTYPE;
    v_recovery_element_id UUID;
    v_lease_expires TIMESTAMPTZ;
    v_result UUID;
BEGIN
    IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$'
        OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_delete_command_id IS NULL OR p_element_id IS NULL THEN
        RAISE EXCEPTION 'invalid photobook canvas restore lease request'
            USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'photobook canvas restore lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT s.id INTO v_session_id FROM account_platform.sessions s
    WHERE s.token_hash = p_session_hash AND s.account_id = v_actor
        AND s.revoked_at IS NULL AND s.expires_at > clock_timestamp() FOR SHARE;
    IF v_session_id IS NULL THEN
        RAISE EXCEPTION 'photobook canvas restore lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_receipt FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        RETURN app_internal.restore_photobook_canvas_element(
            p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
            p_delete_command_id, p_confirmed
        );
    END IF;
    SELECT recovery.element_id INTO v_recovery_element_id
    FROM app_internal.photobook_canvas_element_recovery recovery
    WHERE recovery.delete_command_id = p_delete_command_id AND recovery.actor_id = v_actor
        AND recovery.book_id = p_book_id AND recovery.page_id = p_page_id
        AND recovery.expires_at > clock_timestamp() FOR UPDATE;
    IF v_recovery_element_id IS NULL OR v_recovery_element_id <> p_element_id THEN
        RAISE EXCEPTION 'photobook canvas restore recovery denied'
            USING ERRCODE = '42501';
    END IF;
    SELECT lease.expires_at INTO v_lease_expires FROM photobooks.photobook_element_edit_leases lease
    WHERE lease.page_id = p_page_id AND lease.element_id = p_element_id
        AND lease.actor_id = v_actor AND lease.session_id = v_session_id
        AND lease.lease_token_hash = p_lease_token_hash AND lease.expires_at > clock_timestamp()
    FOR UPDATE;
    IF v_lease_expires IS NULL THEN
        RAISE EXCEPTION 'photobook canvas restore lease denied' USING ERRCODE = '42501';
    END IF;
    v_result := app_internal.restore_photobook_canvas_element(
        p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
        p_delete_command_id, p_confirmed
    );
    IF v_lease_expires <= clock_timestamp() THEN
        RAISE EXCEPTION 'photobook canvas restore lease expired during write'
            USING ERRCODE = '42501';
    END IF;
    DELETE FROM photobooks.photobook_element_edit_leases lease
    WHERE lease.page_id = p_page_id AND lease.element_id = p_element_id
        AND lease.actor_id = v_actor AND lease.session_id = v_session_id
        AND lease.lease_token_hash = p_lease_token_hash;
    RETURN v_result;
END;
$_$;

CREATE FUNCTION app_internal.save_canvas_text(
    p_session TEXT,
    p_book UUID,
    p_page UUID,
    p_generation BIGINT,
    p_element UUID,
    p_epoch UUID,
    p_revision BIGINT,
    p_state BYTEA,
    p_text TEXT
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    current_doc record;
    lease_hash TEXT := encode(sha256(convert_to(gen_random_uuid()::TEXT, 'UTF8')), 'hex');
BEGIN
    SELECT * INTO current_doc FROM app_internal.open_canvas_text(
        p_session, p_book, p_page, p_generation, p_element);
    IF NOT FOUND OR current_doc.epoch IS DISTINCT FROM p_epoch OR
    current_doc.revision IS DISTINCT FROM p_revision THEN
        RAISE EXCEPTION 'canvas changed' USING ERRCODE = '40001';
    END IF;
    IF p_state IS NULL OR octet_length(p_state) = 0 OR p_text IS NULL
        OR char_length(p_text) > 10000 THEN
        RAISE EXCEPTION 'invalid canvas state' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT FROM app_internal.acquire_photobook_element_edit_lease(
        p_session, p_book, p_page, p_element, lease_hash) WHERE acquired) THEN
        RAISE EXCEPTION 'canvas busy' USING ERRCODE = '55P03';
    END IF;
    UPDATE photobooks.canvas_text_documents SET state_bytes = p_state, MATERIALIZED = p_text,
        revision = revision+1 WHERE page_id = p_page AND element_id = p_element;
    PERFORM app_internal.edit_photobook_canvas_text(p_session, gen_random_uuid(), p_book, p_page,
        current_doc.page_version, p_element, p_text, TRUE, lease_hash);
    PERFORM app_internal.release_photobook_element_edit_lease(p_session, p_book, p_page, p_element,
        lease_hash);
    RETURN current_doc.revision+1;
END;
$$;

CREATE FUNCTION app_internal.set_photobook_canvas_image_style(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_opacity DOUBLE PRECISION,
    p_border_color TEXT,
    p_border_width INTEGER,
    p_confirmed BOOLEAN,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session UUID;
    v_session_expiry TIMESTAMPTZ;
    v_lease_expiry TIMESTAMPTZ;
    v_book_resource account_platform.resources%ROWTYPE;
    v_book photobooks.photobooks%ROWTYPE;
    v_page photobooks.pages%ROWTYPE;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_has_receipt BOOLEAN;
    v_fingerprint TEXT;
    v_elements JSONB;
    v_updated JSONB;
    v_targets INTEGER;
    v_revision BIGINT;
BEGIN
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'image style denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL OR p_opacity IS NULL OR p_opacity NOT BETWEEN 0
        AND 1
        OR p_border_color IS NULL OR p_border_color !~ '^#[0-9A-Fa-f]{6}$'
        OR p_border_width IS NULL OR p_border_width NOT BETWEEN 0 AND 24
        OR p_confirmed IS DISTINCT FROM TRUE OR p_lease_token_hash IS NULL
        OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid image style' USING ERRCODE = '22023';
    END IF;
    SELECT id, expires_at INTO v_session, v_session_expiry
    FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF v_session IS NULL THEN
        RAISE EXCEPTION 'image style denied' USING ERRCODE = '42501';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::TEXT || ':' || p_command::TEXT, 0));
    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_book_id, p_page_id, p_expected_page_version, p_element_id, p_opacity,
        upper(p_border_color), p_border_width, p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    v_has_receipt := FOUND;
    IF v_has_receipt AND (v_prior.module <> 'M01'
        OR v_prior.action <> 'photobook.canvas_image.style'
        OR v_prior.request_hash <> v_fingerprint) THEN
        RAISE EXCEPTION 'image style command conflict' USING ERRCODE = '22023';
    END IF;
    IF NOT v_has_receipt THEN
        SELECT expires_at INTO v_lease_expiry FROM photobooks.photobook_element_edit_leases
        WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
            AND session_id = v_session AND lease_token_hash = p_lease_token_hash
            AND expires_at > clock_timestamp() FOR UPDATE;
        IF v_lease_expiry IS NULL THEN
            RAISE EXCEPTION 'image style lease denied' USING ERRCODE = '42501';
        END IF;
    END IF;

    SELECT * INTO v_book_resource FROM account_platform.resources
    WHERE id = p_book_id AND module = 'M01' AND kind = 'photobook'
        AND deleted_at IS NULL AND access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'image style denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_book FROM photobooks.photobooks
    WHERE id = p_book_id AND status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'image style denied' USING ERRCODE = '42501';
    END IF;
    IF v_book_resource.owner_id <> v_actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = v_actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'image style denied' USING ERRCODE = '42501';
    END IF;

    PERFORM 1 FROM account_platform.resources
    WHERE id = p_page_id AND module = 'M01' AND kind = 'page'
        AND deleted_at IS NULL AND access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'image style denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_page FROM photobooks.pages
    WHERE id = p_page_id AND book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'image style denied' USING ERRCODE = '42501';
    END IF;
    IF v_book_resource.owner_id <> v_actor AND v_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = v_actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'image style denied' USING ERRCODE = '42501';
    END IF;
    IF v_session_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'image style session expired' USING ERRCODE = '42501';
    END IF;
    IF v_has_receipt THEN
        RETURN v_prior.result_ref;
    END IF;
    IF v_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale image style page version' USING ERRCODE = '40001';
    END IF;

    v_elements := COALESCE(v_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(v_elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid page elements' USING ERRCODE = '22023';
    END IF;
    SELECT count(*)::INTEGER INTO v_targets FROM jsonb_array_elements(v_elements) item(value)
    WHERE value->>'id' = p_element_id::TEXT;
    IF v_targets <> 1 THEN
        RAISE EXCEPTION 'ambiguous image style target' USING ERRCODE = '22023';
    END IF;
    SELECT count(*)::INTEGER INTO v_targets FROM jsonb_array_elements(v_elements) item(value)
    WHERE value->>'id' = p_element_id::TEXT AND value->>'type' = 'image'
        AND COALESCE(value->>'locked', 'false') <> 'true';
    IF v_targets <> 1 THEN
        RAISE EXCEPTION 'image style target unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT jsonb_agg(CASE WHEN value->>'id' = p_element_id::TEXT THEN
        value || jsonb_build_object('opacity', p_opacity, 'borderColor', upper(p_border_color),
        'borderWidth', p_border_width) ELSE value END ORDER BY ord)
    INTO v_updated FROM jsonb_array_elements(v_elements) WITH ORDINALITY item(value, ord);

    UPDATE photobooks.pages SET content = jsonb_set(v_page.content, '{elements}', v_updated, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO v_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M01', 'photobook.canvas_image.style', v_fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M01', 'photobook.canvas_image.style', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M01', p_book_id, v_revision,
        'photobook.canvas.image_styled');
    IF v_lease_expiry <= clock_timestamp() OR v_session_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'image style lease or session expired' USING ERRCODE = '42501';
    END IF;
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.set_photobook_canvas_shape_style(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_fill_color TEXT,
    p_border_color TEXT,
    p_border_width INTEGER,
    p_opacity DOUBLE PRECISION,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    target_count INTEGER;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_fill_color IS NULL OR p_fill_color !~ '^#[0-9A-Fa-f]{6}$'
        OR p_border_color IS NULL OR p_border_color !~ '^#[0-9A-Fa-f]{6}$'
        OR p_border_width IS NULL OR p_border_width NOT BETWEEN 0 AND 24
        OR p_opacity IS NULL OR p_opacity NOT BETWEEN 0 AND 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook shape style request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_element_id, upper(p_fill_color), upper(p_border_color),
        p_border_width, p_opacity, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.canvas_shape.style'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook shape style command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    SELECT count(*)::INTEGER INTO target_count FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id' = p_element_id::TEXT AND value->>'type' = 'shape'
        AND value->>'role' = 'canvas' AND COALESCE(value->>'locked', 'false') <> 'true';
    IF target_count <> 1 THEN
        RAISE EXCEPTION 'photobook shape style unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(CASE WHEN value->>'id' = p_element_id::TEXT THEN value ||
        jsonb_build_object(
        'fillColor', upper(p_fill_color), 'borderColor', upper(p_border_color),
        'borderWidth', p_border_width, 'opacity', p_opacity
    ) ELSE value END ORDER BY ord), '[]'::JSONB)
    INTO updated_elements FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value, ord);

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.canvas_shape.style', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.canvas_shape.style', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.canvas.shape_styled');
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.set_photobook_canvas_shape_style(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_fill_color TEXT,
    p_border_color TEXT,
    p_border_width INTEGER,
    p_opacity DOUBLE PRECISION,
    p_confirmed BOOLEAN,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session UUID;
    v_expiry TIMESTAMPTZ;
BEGIN
    IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid canvas lease' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT id INTO v_session FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = v_actor AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF v_session IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM app_internal.command_receipts
        WHERE actor_id = v_actor AND command_id = p_command) THEN
        RETURN app_internal.set_photobook_canvas_shape_style(
            p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
            p_element_id, p_fill_color, p_border_color, p_border_width, p_opacity, p_confirmed
        );
    END IF;
    SELECT expires_at INTO v_expiry FROM photobooks.photobook_element_edit_leases
    WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
        AND session_id = v_session AND lease_token_hash = p_lease_token_hash
        AND expires_at > clock_timestamp() FOR UPDATE;
    IF v_expiry IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.set_photobook_canvas_shape_style(
        p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
        p_element_id, p_fill_color, p_border_color, p_border_width, p_opacity, p_confirmed
    );
    IF v_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'canvas lease expired' USING ERRCODE = '42501';
    END IF;
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.set_photobook_page_element_state(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_hidden BOOLEAN,
    p_locked BOOLEAN,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    target_count INTEGER;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_hidden IS NULL OR p_locked IS NULL OR p_confirmed IS DISTINCT
        FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook element state request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version,
        p_element_id, p_hidden, p_locked, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.element_state'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook element state command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook element state denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook element state denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook element state denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook element state denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook element state denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook element state denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    SELECT count(*)::INTEGER INTO target_count FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id' = p_element_id::TEXT AND value->>'type' IN ('text', 'image', 'sticker',
        'shape');
    IF target_count <> 1 THEN
        RAISE EXCEPTION 'photobook element state unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(CASE WHEN value->>'id' = p_element_id::TEXT
        THEN jsonb_set(jsonb_set(value, '{hidden}', to_jsonb(p_hidden), TRUE), '{locked}', to_jsonb(
        p_locked), TRUE)
        ELSE value END ORDER BY ordinality), '[]'::JSONB)
    INTO updated_elements FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value,
        ordinality);

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.element_state', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.element_state', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.element_state_updated');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.set_photobook_page_element_state(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_hidden BOOLEAN,
    p_locked BOOLEAN,
    p_confirmed BOOLEAN,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session UUID;
    v_expiry TIMESTAMPTZ;
BEGIN
    IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid canvas lease' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT id INTO v_session FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = v_actor AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF v_session IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM app_internal.command_receipts
        WHERE actor_id = v_actor AND command_id = p_command) THEN
        RETURN app_internal.set_photobook_page_element_state(
            p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
            p_element_id, p_hidden, p_locked, p_confirmed
        );
    END IF;
    SELECT expires_at INTO v_expiry FROM photobooks.photobook_element_edit_leases
    WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
        AND session_id = v_session AND lease_token_hash = p_lease_token_hash
        AND expires_at > clock_timestamp() FOR UPDATE;
    IF v_expiry IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.set_photobook_page_element_state(
        p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
        p_element_id, p_hidden, p_locked, p_confirmed
    );
    IF v_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'canvas lease expired' USING ERRCODE = '42501';
    END IF;
    DELETE FROM photobooks.photobook_element_edit_leases
    WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
        AND session_id = v_session AND lease_token_hash = p_lease_token_hash;
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.set_photobook_page_image_crop(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_crop JSONB,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_confirmed IS DISTINCT FROM TRUE
        OR (p_crop IS NOT NULL AND (
        jsonb_typeof(p_crop) <> 'object'
        OR NOT (p_crop ?& ARRAY['zoom', 'x', 'y'])
        OR p_crop-'zoom'-'x'-'y' <> '{}'::JSONB
        OR jsonb_typeof(p_crop->'zoom') <> 'number'
        OR jsonb_typeof(p_crop->'x') <> 'number'
        OR jsonb_typeof(p_crop->'y') <> 'number'
        OR (p_crop->>'zoom')::NUMERIC NOT BETWEEN 1 AND 3
        OR (p_crop->>'x')::NUMERIC NOT BETWEEN -1 AND 1
        OR (p_crop->>'y')::NUMERIC NOT BETWEEN -1 AND 1
    )) THEN
        RAISE EXCEPTION 'invalid photobook image crop request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version,
        p_element_id, p_crop, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.image_crop'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook image crop command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook image crop denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook image crop denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook image crop denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page image crop denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page image crop denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook page image crop denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(elements) e
        WHERE e->>'id' = p_element_id::TEXT AND e->>'type' = 'image') THEN
        RAISE EXCEPTION 'photobook image crop element unavailable'
            USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(elements) e
        WHERE e->>'id' = p_element_id::TEXT AND e->>'locked' = 'true') THEN
        RAISE EXCEPTION 'photobook image crop element locked' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(CASE WHEN e->>'id' = p_element_id::TEXT
        THEN CASE WHEN p_crop IS NULL THEN e-'crop' ELSE jsonb_set(e, '{crop}', p_crop, TRUE) END
        ELSE e END ORDER BY ord), '[]'::JSONB)
    INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(e, ord);

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.image_crop', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.image_crop', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.image_crop_updated');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.set_photobook_page_image_crop(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_crop JSONB,
    p_confirmed BOOLEAN,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session UUID;
    v_expiry TIMESTAMPTZ;
BEGIN
    IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid canvas lease' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT id INTO v_session FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = v_actor AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF v_session IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM app_internal.command_receipts
        WHERE actor_id = v_actor AND command_id = p_command) THEN
        RETURN app_internal.set_photobook_page_image_crop(
            p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
            p_element_id, p_crop, p_confirmed
        );
    END IF;
    SELECT expires_at INTO v_expiry FROM photobooks.photobook_element_edit_leases
    WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
        AND session_id = v_session AND lease_token_hash = p_lease_token_hash
        AND expires_at > clock_timestamp() FOR UPDATE;
    IF v_expiry IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.set_photobook_page_image_crop(
        p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
        p_element_id, p_crop, p_confirmed
    );
    IF v_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'canvas lease expired' USING ERRCODE = '42501';
    END IF;
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.update_photobook_page_element_layout(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_layout JSONB,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_layout IS NULL OR jsonb_typeof(p_layout) <> 'object'
        OR NOT (p_layout ?& ARRAY['x', 'y', 'width', 'height'])
        OR p_layout-'x'-'y'-'width'-'height' <> '{}'::JSONB
        OR jsonb_typeof(p_layout->'x') <> 'number' OR jsonb_typeof(p_layout->'y') <> 'number'
        OR jsonb_typeof(p_layout->'width') <> 'number' OR jsonb_typeof(p_layout->'height') <>
        'number'
        OR (p_layout->>'x')::NUMERIC NOT BETWEEN -1 AND 2
        OR (p_layout->>'y')::NUMERIC NOT BETWEEN -1 AND 2
        OR (p_layout->>'width')::NUMERIC NOT BETWEEN 0.02 AND 2
        OR (p_layout->>'height')::NUMERIC NOT BETWEEN 0.02 AND 2
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook element layout request'
            USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version,
        p_element_id, p_layout, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.layout'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook element layout command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook layout denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook layout denied' USING ERRCODE = '42501';
    END IF;

    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook layout denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page layout denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page layout denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook page layout denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(elements) e
        WHERE e->>'id' = p_element_id::TEXT AND e->>'type' IN ('text', 'image', 'sticker', 'shape'))
        THEN
        RAISE EXCEPTION 'photobook layout element unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(CASE WHEN e->>'id' = p_element_id::TEXT
        THEN jsonb_set(e, '{layout}', p_layout, TRUE) ELSE e END ORDER BY ord), '[]'::JSONB)
    INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(e, ord);

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.layout', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.layout', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.layout_updated');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.update_photobook_page_element_layout(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_layout JSONB,
    p_confirmed BOOLEAN,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session_id UUID;
    v_receipt app_internal.command_receipts%ROWTYPE;
    v_lease_expires TIMESTAMPTZ;
    v_result UUID;
BEGIN
    IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$'
        OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_element_id IS NULL THEN
        RAISE EXCEPTION 'invalid photobook layout lease request' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'photobook layout lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT s.id INTO v_session_id FROM account_platform.sessions s
    WHERE s.token_hash = p_session_hash AND s.account_id = v_actor
        AND s.revoked_at IS NULL AND s.expires_at > clock_timestamp() FOR SHARE;
    IF v_session_id IS NULL THEN
        RAISE EXCEPTION 'photobook layout lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_receipt FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        RETURN app_internal.update_photobook_page_element_layout(
            p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
            p_element_id, p_layout, p_confirmed
        );
    END IF;
    SELECT lease.expires_at INTO v_lease_expires
    FROM photobooks.photobook_element_edit_leases lease
    WHERE lease.page_id = p_page_id AND lease.element_id = p_element_id
        AND lease.actor_id = v_actor AND lease.session_id = v_session_id
        AND lease.lease_token_hash = p_lease_token_hash
        AND lease.expires_at > clock_timestamp() FOR UPDATE;
    IF v_lease_expires IS NULL THEN
        RAISE EXCEPTION 'photobook layout lease denied' USING ERRCODE = '42501';
    END IF;
    v_result := app_internal.update_photobook_page_element_layout(
        p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
        p_element_id, p_layout, p_confirmed
    );
    IF v_lease_expires <= clock_timestamp() THEN
        RAISE EXCEPTION 'photobook layout lease expired during write'
            USING ERRCODE = '42501';
    END IF;
    DELETE FROM photobooks.photobook_element_edit_leases
    WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
        AND session_id = v_session_id AND lease_token_hash = p_lease_token_hash;
    RETURN v_result;
END;
$_$;

CREATE FUNCTION app_internal.update_photobook_page_element_transform(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_rotation NUMERIC,
    p_layer_action TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    layer_count INTEGER;
    old_ordinal INTEGER;
    target_ordinal INTEGER;
    target_count INTEGER;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_rotation IS NULL OR p_rotation NOT BETWEEN -180 AND 180
        OR p_layer_action IS NULL OR (p_layer_action NOT IN ('none', 'front', 'back', 'forward',
        'backward') AND p_layer_action !~ '^set:[0-9]{1,5}$')
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook element transform request'
            USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version,
        p_element_id, p_rotation, p_layer_action, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.transform'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook element transform command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook transform denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook transform denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook transform denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page transform denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page transform denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook page transform denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    layer_count := jsonb_array_length(elements);
    SELECT count(*)::INTEGER, min(ord)::INTEGER INTO target_count, old_ordinal
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(e, ord)
    WHERE e->>'id' = p_element_id::TEXT AND e->>'type' IN ('text', 'image', 'sticker', 'shape');
    IF target_count <> 1 THEN
        RAISE EXCEPTION 'photobook transform element unavailable' USING ERRCODE = '42501';
    END IF;

    IF p_layer_action ~ '^set:[0-9]{1,5}$' THEN
        target_ordinal := substring(p_layer_action FROM 5)::INTEGER+1;
        IF target_ordinal < 1 OR target_ordinal > layer_count THEN
            RAISE EXCEPTION 'invalid photobook element layer order'
                USING ERRCODE = '22023';
        END IF;
    END IF;
    SELECT COALESCE(jsonb_agg(
        CASE WHEN item.e->>'id' = p_element_id::TEXT
        THEN jsonb_set(item.e, '{rotation}', to_jsonb(p_rotation), TRUE)
        ELSE item.e END
        ORDER BY CASE
        WHEN p_layer_action ~ '^set:[0-9]{1,5}$' THEN CASE
        WHEN item.ord = old_ordinal THEN target_ordinal
        WHEN old_ordinal < target_ordinal AND item.ord > old_ordinal
        AND item.ord <= target_ordinal THEN item.ord-1
        WHEN old_ordinal > target_ordinal AND item.ord >= target_ordinal
        AND item.ord < old_ordinal THEN item.ord+1
        ELSE item.ord END
        WHEN p_layer_action = 'front' THEN CASE WHEN item.ord = old_ordinal THEN layer_count
        ELSE item.ord-CASE WHEN item.ord > old_ordinal THEN 1 ELSE 0 END END
        WHEN p_layer_action = 'back' THEN CASE WHEN item.ord = old_ordinal THEN 1
        ELSE item.ord+CASE WHEN item.ord < old_ordinal THEN 1 ELSE 0 END END
        WHEN p_layer_action = 'forward' THEN CASE WHEN item.ord = old_ordinal THEN LEAST(layer_count,
        old_ordinal+1) WHEN item.ord = old_ordinal+1 THEN old_ordinal
        ELSE item.ord END
        WHEN p_layer_action = 'backward' THEN CASE WHEN item.ord = old_ordinal THEN GREATEST(1,
        old_ordinal-1) WHEN item.ord = old_ordinal-1 THEN old_ordinal
        ELSE item.ord END
        ELSE item.ord END), '[]'::JSONB)
    INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(e, ord);

    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO current_book.version;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.transform', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.transform', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, current_book.version,
        'photobook.page.transform_updated');
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.update_photobook_page_element_transform(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_rotation NUMERIC,
    p_layer_action TEXT,
    p_confirmed BOOLEAN,
    p_lease_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID;
    v_session UUID;
    v_expiry TIMESTAMPTZ;
BEGIN
    IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid canvas lease' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT id INTO v_session FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = v_actor AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF v_session IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM app_internal.command_receipts
        WHERE actor_id = v_actor AND command_id = p_command) THEN
        RETURN app_internal.update_photobook_page_element_transform(
            p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
            p_element_id, p_rotation, p_layer_action, p_confirmed
        );
    END IF;
    SELECT expires_at INTO v_expiry FROM photobooks.photobook_element_edit_leases
    WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
        AND session_id = v_session AND lease_token_hash = p_lease_token_hash
        AND expires_at > clock_timestamp() FOR UPDATE;
    IF v_expiry IS NULL THEN
        RAISE EXCEPTION 'canvas lease denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.update_photobook_page_element_transform(
        p_session_hash, p_command, p_book_id, p_page_id, p_expected_page_version,
        p_element_id, p_rotation, p_layer_action, p_confirmed
    );
    IF v_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'canvas lease expired' USING ERRCODE = '42501';
    END IF;
    DELETE FROM photobooks.photobook_element_edit_leases
    WHERE page_id = p_page_id AND element_id = p_element_id AND actor_id = v_actor
        AND session_id = v_session AND lease_token_hash = p_lease_token_hash;
    RETURN p_page_id;
END;
$_$;
