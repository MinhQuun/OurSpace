-- Photobooks / Pages

CREATE FUNCTION app_internal.can_read_photobook_page(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM photobooks.pages p
        JOIN photobooks.photobooks b ON b.id = p.book_id
        JOIN account_platform.resources book_resource ON book_resource.id = b.id
        AND book_resource.deleted_at IS NULL
        JOIN account_platform.resources page_resource ON page_resource.id = p.id
        AND page_resource.deleted_at IS NULL
        CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
        WHERE p.id = p_page_id AND p.book_id = p_book_id AND caller.actor IS NOT NULL
        AND app_internal.can_read_resource(p_session_hash, p_book_id)
        AND (p.access_mode = 'inherited' OR app_internal.can_read_resource(p_session_hash, p.id))
    );
$$;

CREATE FUNCTION app_internal.create_photobook_page(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_expected_book_version BIGINT,
    p_source_page_id UUID DEFAULT NULL::UUID,
    p_expected_page_version BIGINT DEFAULT NULL::BIGINT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    owner_id UUID;
    current_book photobooks.photobooks%ROWTYPE;
    source_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    page_id UUID;
    page_position BIGINT;
    page_title TEXT := 'Page mới';
    page_content JSONB := '{"elements":[]}'::JSONB;
    page_access TEXT := 'inherited';
    request_hash TEXT;
    event_revision BIGINT;
    action_name TEXT;
    event_name TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL
        OR p_expected_book_version IS NULL OR p_expected_book_version < 1
        OR ((p_source_page_id IS NULL) <> (p_expected_page_version IS NULL))
        OR (p_expected_page_version IS NOT NULL AND p_expected_page_version < 1) THEN
        RAISE EXCEPTION 'invalid photobook page creation' USING ERRCODE = '22023';
    END IF;

    action_name := CASE WHEN p_source_page_id IS NULL THEN 'photobook.page.add'
        ELSE 'photobook.page.duplicate' END;
    event_name := CASE WHEN p_source_page_id IS NULL THEN 'photobook.page.added'
        ELSE 'photobook.page.duplicated' END;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    request_hash := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_expected_book_version,
        p_source_page_id, p_expected_page_version)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> action_name OR prior.request_hash <>
            request_hash THEN
            RAISE EXCEPTION 'photobook page command conflict' USING ERRCODE = '22023';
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
        RAISE EXCEPTION 'photobook page creation denied' USING ERRCODE = '42501';
    END IF;
    owner_id := current_book.owner_id;
    IF current_book.version < p_expected_book_version THEN
        RAISE EXCEPTION 'future photobook version' USING ERRCODE = '22023';
    END IF;

    IF p_source_page_id IS NOT NULL THEN
        SELECT p.* INTO source_page FROM photobooks.pages p
        JOIN account_platform.resources pr ON pr.id = p.id
        WHERE p.id = p_source_page_id AND p.book_id = p_book_id AND pr.deleted_at IS NULL
            AND app_internal.can_read_photobook_page(p_session_hash, p_book_id, p.id)
        FOR UPDATE OF p, pr;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'photobook source page denied' USING ERRCODE = '42501';
        END IF;
        IF source_page.version <> p_expected_page_version THEN
            RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
        END IF;
        page_title := source_page.title;
        page_access := source_page.access_mode;
        page_content := jsonb_set(
            source_page.content,
            '{elements}',
            COALESCE((
            SELECT jsonb_agg(
            CASE WHEN jsonb_typeof(item.value) = 'object'
            THEN jsonb_set(item.value, '{id}', to_jsonb(gen_random_uuid()::TEXT), TRUE)
            ELSE item.value END
            ORDER BY item.ordinality
        )
            FROM jsonb_array_elements(COALESCE(source_page.content->'elements', '[]'::JSONB))
            WITH ORDINALITY AS item(value, ordinality)
        ), '[]'::JSONB),
            TRUE
        );
    END IF;

    SELECT COALESCE(max(p.page_order), 0)+1 INTO page_position
    FROM photobooks.pages p JOIN account_platform.resources pr ON pr.id = p.id
    WHERE p.book_id = p_book_id AND pr.deleted_at IS NULL;
    page_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (page_id, 'M01', 'page', owner_id, 'standard');
    INSERT INTO photobooks.pages(id, book_id, owner_id, page_order, title, content, access_mode)
    VALUES (page_id, p_book_id, owner_id, page_position, page_title,
        CASE WHEN p_source_page_id IS NULL THEN page_content
        ELSE app_internal.rebind_photobook_slots(source_page.content, page_content) END, page_access);
    IF p_source_page_id IS NOT NULL AND page_content ? 'templateSlotIds' THEN
        PERFORM app_internal.link_copied_photobook_slots(p_session_hash, p_book_id, page_id,
            app_internal.rebind_photobook_slots(source_page.content, page_content));
    END IF;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO event_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', action_name, request_hash, page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', action_name, page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, event_revision, event_name);
    RETURN page_id;
END;
$$;

CREATE FUNCTION app_internal.delete_photobook_page(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_book_version BIGINT,
    p_expected_page_version BIGINT,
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
    old_order BIGINT;
    last_order BIGINT;
    offset_order BIGINT;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_book_version IS NULL OR p_expected_book_version < 1
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook page deletion' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_book_version, p_expected_page_version, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.delete'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook page delete command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT r.* INTO book_resource FROM account_platform.resources r
        WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status NOT IN ('archived', 'trashed') FOR UPDATE;
    IF NOT FOUND OR book_resource.id IS NULL THEN
        RAISE EXCEPTION 'photobook page deletion denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (SELECT 1 FROM account_platform.resource_grants
        g JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active') THEN
        RAISE EXCEPTION 'photobook page deletion denied' USING ERRCODE = '42501';
    END IF;
    SELECT r.* INTO page_resource FROM account_platform.resources r
        WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND OR page_resource.id IS NULL THEN
        RAISE EXCEPTION 'photobook page deletion denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id WHERE g.resource_id = p_page_id AND g.grantee_id = actor
        AND g.role = 'editor' AND g.revoked_at IS NULL AND s.state = 'active') THEN
        RAISE EXCEPTION 'photobook page deletion denied' USING ERRCODE = '42501';
    END IF;
    IF current_book.version <> p_expected_book_version OR current_page.version <>
        p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;
    SELECT count(*) INTO last_order FROM photobooks.pages p JOIN account_platform.resources r ON r.id
        = p.id AND r.deleted_at IS NULL WHERE p.book_id = p_book_id;
    IF last_order <= 1 THEN
        RAISE EXCEPTION 'photobook must retain one page' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(max(p.page_order), 0) INTO last_order FROM photobooks.pages p
        WHERE p.book_id = p_book_id;
    old_order := current_page.page_order;
    SELECT count(*) INTO offset_order FROM photobooks.pages p JOIN account_platform.resources r ON r.id
        = p.id AND r.deleted_at IS NULL WHERE p.book_id = p_book_id;
    offset_order := last_order+offset_order+2;
    INSERT INTO photobooks.page_recoveries(page_id, book_id, original_page_order, deleted_by)
        VALUES (p_page_id, p_book_id, old_order, actor);
    UPDATE photobooks.pages SET page_order = last_order+1, updated_at = clock_timestamp(), version =
        version+1 WHERE id = p_page_id;
    UPDATE account_platform.resources SET deleted_at = clock_timestamp()
        WHERE id = p_page_id;
    UPDATE photobooks.pages SET page_order = page_order+offset_order
        WHERE book_id = p_book_id AND id <> p_page_id AND page_order > old_order
        AND EXISTS (SELECT 1 FROM account_platform.resources r WHERE r.id = photobooks.pages.id
        AND r.deleted_at IS NULL);
    UPDATE photobooks.pages SET page_order = page_order-offset_order-1, updated_at = clock_timestamp
        (), version = version+1
    WHERE book_id = p_book_id AND id <> p_page_id AND page_order > offset_order;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref) VALUES (actor, p_command, 'M01', 'photobook.page.delete', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id) VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.delete',
        p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type) VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id,
        book_revision, 'photobook.page.deleted');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.edit_photobook_page_text(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_title TEXT,
    p_text TEXT,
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
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_title IS NULL OR p_title ~ '^[[:space:]]*$' OR p_text IS NULL
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook page edit' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version,
        p_element_id, p_title, p_text, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.edit'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook page edit command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook edit denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed') FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook edit denied' USING ERRCODE = '42501';
    END IF;

    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook edit denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE = '42501';
    END IF;

    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(elements) e
        WHERE e->>'id' = p_element_id::TEXT AND e->>'type' <> 'text') THEN
        RAISE EXCEPTION 'element is not editable text' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(jsonb_agg(CASE WHEN e->>'id' = p_element_id::TEXT
        THEN jsonb_set(e, '{text}', to_jsonb(p_text), TRUE) ELSE e END
        ORDER BY ord), '[]'::JSONB)
    INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(e, ord);
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(elements) e WHERE e->>'id' = p_element_id::TEXT)
        THEN
        updated_elements := updated_elements || jsonb_build_array(jsonb_build_object(
            'id', p_element_id, 'type', 'text', 'text', p_text));
    END IF;

    UPDATE photobooks.pages SET title = p_title,
        content = jsonb_set(current_page.content, '{elements}', updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1
    WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.edit', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.edit', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.updated');
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.notify_photobook_page_changed()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NEW.title IS NOT DISTINCT FROM OLD.title
        AND NEW.content IS NOT DISTINCT FROM OLD.content
        AND NEW.page_order IS NOT DISTINCT FROM OLD.page_order
        AND NEW.version IS NOT DISTINCT FROM OLD.version THEN
        RETURN NEW;
    END IF;

    PERFORM pg_catalog.pg_notify(
        'photobook_page_changed',
        jsonb_build_object('bookId', NEW.book_id, 'pageId', NEW.id)::TEXT
    );
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.notify_photobook_page_list_changed()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.page_order IS NOT DISTINCT FROM OLD.page_order THEN
        RETURN NEW;
    END IF;
    PERFORM pg_catalog.pg_notify('photobook_page_list_changed', NEW.book_id::TEXT);
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.photobook_actor_can_read_page(
    p_actor UUID,
    p_book_id UUID,
    p_page_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM photobooks.pages p JOIN photobooks.photobooks b ON b.id = p.book_id
        JOIN account_platform.resources br ON br.id = b.id
        WHERE p.id = p_page_id AND p.book_id = p_book_id
        AND b.status NOT IN ('archived', 'trashed')
        AND app_internal.resource_actor_can_read(p_actor, b.id)
        AND (p.access_mode = 'inherited' OR
        app_internal.resource_actor_can_read(p_actor, p.id))
    )
$$;

CREATE FUNCTION app_internal.photobook_page_manager_state(p_session_hash TEXT, p_book_id UUID)
RETURNS TABLE(
    can_manage_pages BOOLEAN,
    can_manage_page_access BOOLEAN,
    page_access_modes JSONB,
    deleted_pages JSONB
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    can_manage BOOLEAN := FALSE;
    owner_access BOOLEAN := FALSE;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_book_id IS NULL THEN
        RETURN QUERY SELECT FALSE, FALSE, '[]'::JSONB, '[]'::JSONB;
        RETURN;
    END IF;
    SELECT EXISTS (
        SELECT 1 FROM photobooks.photobooks b JOIN account_platform.resources r ON r.id = b.id
        WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed')
        AND r.deleted_at IS NULL AND r.owner_id = actor
    ) INTO owner_access;
    SELECT EXISTS (
        SELECT 1 FROM photobooks.photobooks b JOIN account_platform.resources r ON r.id = b.id
        WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed')
        AND r.deleted_at IS NULL
        AND (r.owner_id = actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = b.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ))
    ) INTO can_manage;
    RETURN QUERY SELECT can_manage, owner_access,
        CASE WHEN can_manage THEN COALESCE((
        SELECT jsonb_agg(jsonb_build_object('id', p.id, 'accessMode', p.access_mode)
        ORDER BY p.page_order, p.id)
        FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
        AND r.deleted_at IS NULL WHERE p.book_id = p_book_id
        AND (owner_access OR p.access_mode = 'inherited' OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ))
    ), '[]'::JSONB) ELSE '[]'::JSONB END,
        CASE WHEN can_manage THEN COALESCE((
        SELECT jsonb_agg(jsonb_build_object('id', p.id, 'pageOrder', rec.original_page_order,
        'title', p.title, 'version', p.version, 'accessMode', p.access_mode)
        ORDER BY rec.deleted_at DESC, p.id)
        FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
        AND r.deleted_at IS NOT NULL
        JOIN photobooks.page_recoveries rec ON rec.page_id = p.id AND rec.restored_at IS NULL
        WHERE p.book_id = p_book_id AND (owner_access OR p.access_mode = 'inherited'
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ))
    ), '[]'::JSONB) ELSE '[]'::JSONB END;
END;
$$;

CREATE FUNCTION app_internal.place_photobook_page_media(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_media_id UUID,
    p_variant_id UUID,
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
    source_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    usage_command UUID;
    elements JSONB;
    updated_elements JSONB;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_media_id IS NULL OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook page media placement' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_book_id, p_page_id, p_expected_page_version, p_element_id, p_media_id, p_variant_id,
        p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.media.place'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook page media command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook edit denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed') FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook edit denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook edit denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    SELECT r.* INTO source_resource FROM account_platform.resources r
        JOIN media_library.media m ON m.id = r.id
    WHERE r.id = p_media_id AND r.module = 'M02' AND r.kind = 'media'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, p_media_id)
    FOR SHARE OF r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'media source denied' USING ERRCODE = '42501';
    END IF;
    IF p_variant_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM media_library.media_variants v
        WHERE v.id = p_variant_id AND v.media_id = p_media_id AND v.state = 'ready'
    ) THEN
        RAISE EXCEPTION 'media variant unavailable' USING ERRCODE = '22023';
    END IF;

    -- A shared or inherited Page may reference only media already readable by every
    -- current book/page reader. The caller must make an explicit M02 share/copy choice first.
    IF EXISTS (
        SELECT 1 FROM account_platform.resource_grants audience
        JOIN account_platform.couple_spaces audience_space ON audience_space.id = audience.space_id
        WHERE audience.resource_id = CASE WHEN current_page.access_mode = 'private' THEN p_page_id
        ELSE p_book_id END
        AND audience.role IN ('viewer', 'commenter', 'editor')
        AND audience.revoked_at IS NULL AND audience_space.state = 'active'
        AND audience.grantee_id <> source_resource.owner_id
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants source_grant
        JOIN account_platform.couple_spaces source_space ON source_space.id = source_grant.space_id
        WHERE source_grant.resource_id = p_media_id
        AND source_grant.grantee_id = audience.grantee_id
        AND source_grant.role IN ('viewer', 'commenter', 'editor')
        AND source_grant.revoked_at IS NULL AND source_space.state = 'active'
    )
    ) THEN
        RAISE EXCEPTION 'media must be explicitly shared with page readers'
            USING ERRCODE = '42501';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(elements) e WHERE e->>'id' = p_element_id::TEXT)
        THEN
        RAISE EXCEPTION 'photobook element already exists' USING ERRCODE = '22023';
    END IF;

    -- Reusing the deterministic child command makes the M02 usage record retry with
    -- the M01 placement command in the same transaction.
    usage_command := md5(p_command::TEXT || ':m02-photobook-page-media')::UUID;
    PERFORM app_internal.register_media_usage_link(
        p_session_hash, usage_command, p_media_id, p_variant_id, 'M01', p_page_id, p_element_id,
        'photobook_page', TRUE
    );

    updated_elements := elements || jsonb_build_array(jsonb_build_object(
        'id', p_element_id, 'type', 'image', 'mediaId', p_media_id, 'variantId', p_variant_id
    ));
    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.media.place', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.media.place', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.media.placed');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.reorder_photobook_pages(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_expected_book_version BIGINT,
    p_pages JSONB
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    book_owner UUID;
    current_book_version BIGINT;
    active_count BIGINT;
    manageable_count BIGINT;
    total_count BIGINT;
    maximum_order BIGINT;
    offset_order BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    event_revision BIGINT;
    movable_slots JSONB;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_expected_book_version IS NULL
        OR p_expected_book_version < 1 OR jsonb_typeof(p_pages) <> 'array'
        OR jsonb_array_length(p_pages) < 1
        OR EXISTS (
        SELECT 1 FROM jsonb_array_elements(p_pages) item
        WHERE jsonb_typeof(item) <> 'object'
        OR (SELECT array_agg(KEY ORDER BY KEY) FROM jsonb_object_keys(item) KEY) <> ARRAY['id',
        'version']::TEXT[]
        OR item->>'id' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        OR item->>'version' !~ '^[1-9][0-9]*$'
    ) THEN
        RAISE EXCEPTION 'invalid photobook page order' USING ERRCODE = '22023';
    END IF;

    IF (SELECT count(DISTINCT item->>'id') FROM jsonb_array_elements(p_pages) item) <>
        jsonb_array_length(p_pages) THEN
        RAISE EXCEPTION 'duplicate photobook page in order' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_expected_book_version,
        p_pages)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.reorder'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook page reorder command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN TRUE;
    END IF;

    SELECT r.owner_id, b.version INTO book_owner, current_book_version
    FROM photobooks.photobooks b JOIN account_platform.resources r ON r.id = b.id
    WHERE b.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND b.status NOT IN ('archived', 'trashed') AND app_internal.can_read_resource(
        p_session_hash, b.id)
        AND (r.owner_id = actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = b.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ))
    FOR UPDATE OF b, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page reorder denied' USING ERRCODE = '42501';
    END IF;
    IF current_book_version <> p_expected_book_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;

    PERFORM p.id FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
    WHERE p.book_id = p_book_id AND r.deleted_at IS NULL ORDER BY p.id FOR UPDATE OF p, r;
    SELECT count(*) INTO active_count FROM photobooks.pages p JOIN account_platform.resources r ON r.id
        = p.id
    WHERE p.book_id = p_book_id AND r.deleted_at IS NULL;
    SELECT count(*) INTO manageable_count FROM photobooks.pages p JOIN account_platform.resources r
        ON r.id = p.id
    WHERE p.book_id = p_book_id AND r.deleted_at IS NULL
        AND (book_owner = actor OR p.access_mode = 'inherited' OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ));
    IF manageable_count <> jsonb_array_length(p_pages) OR EXISTS (
        SELECT 1 FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
        WHERE p.book_id = p_book_id AND r.deleted_at IS NULL
        AND (book_owner = actor OR p.access_mode = 'inherited' OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    )) AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(p_pages) item WHERE (item->>'id')::UUID = p.id
        AND (item->>'version')::BIGINT = p.version
    )
    ) OR EXISTS (
        SELECT 1 FROM jsonb_array_elements(p_pages) item
        WHERE NOT EXISTS (SELECT 1 FROM photobooks.pages p JOIN account_platform.resources r ON r.id
        = p.id
        WHERE p.id = (item->>'id')::UUID AND p.book_id = p_book_id
        AND r.deleted_at IS NULL
        AND p.version = (item->>'version')::BIGINT
        AND (book_owner = actor OR p.access_mode = 'inherited' OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    )))
    ) THEN
        RAISE EXCEPTION 'stale photobook page set' USING ERRCODE = '40001';
    END IF;

    SELECT jsonb_agg(jsonb_build_object('position', p.page_order) ORDER BY p.page_order)
    INTO movable_slots FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
    WHERE p.book_id = p_book_id AND r.deleted_at IS NULL
        AND (book_owner = actor OR p.access_mode = 'inherited' OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ));

    SELECT count(*), COALESCE(max(page_order), 0) INTO total_count, maximum_order
    FROM photobooks.pages WHERE book_id = p_book_id;
    offset_order := maximum_order+total_count+1;
    UPDATE photobooks.pages SET page_order = page_order+offset_order
        WHERE book_id = p_book_id;
    UPDATE photobooks.pages p SET page_order = p.page_order+offset_order
    FROM account_platform.resources r WHERE r.id = p.id AND p.book_id = p_book_id
        AND r.deleted_at IS NOT NULL;
    UPDATE photobooks.pages p SET page_order = p.page_order-offset_order
    FROM account_platform.resources r WHERE r.id = p.id AND p.book_id = p_book_id
        AND r.deleted_at IS NULL
        AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_pages) item
        WHERE (item->>'id')::UUID = p.id);
    UPDATE photobooks.pages p SET page_order = ordered.position
    FROM (
        SELECT (requested.item->>'id')::UUID AS id, (slot.item->>'position')::BIGINT AS position
        FROM jsonb_array_elements(p_pages) WITH ORDINALITY AS requested(item, ordinality)
        JOIN jsonb_array_elements(movable_slots) WITH ORDINALITY AS slot(item, ordinality)
        ON requested.ordinality = slot.ordinality
    ) ordered
    WHERE p.id = ordered.id AND p.book_id = p_book_id;

    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO event_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.reorder', fingerprint, p_book_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.reorder', p_book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, event_revision,
        'photobook.pages.reordered');
    RETURN TRUE;
END;
$_$;

CREATE FUNCTION app_internal.restore_photobook_page(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_book_version BIGINT,
    p_expected_page_version BIGINT,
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
    recovery photobooks.page_recoveries%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    position BIGINT;
    active_count BIGINT;
    offset_order BIGINT;
    maximum_order BIGINT;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_book_version IS NULL OR p_expected_book_version < 1
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook page restore' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_book_version, p_expected_page_version, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.restore'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook page restore command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT r.* INTO book_resource FROM account_platform.resources r
        WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status NOT IN ('archived', 'trashed') FOR UPDATE;
    IF NOT FOUND OR book_resource.id IS NULL THEN
        RAISE EXCEPTION 'photobook page restore denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (SELECT 1 FROM account_platform.resource_grants
        g JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p_book_id
        AND g.grantee_id = actor AND g.role = 'editor' AND g.revoked_at IS NULL
        AND s.state = 'active') THEN
        RAISE EXCEPTION 'photobook page restore denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    SELECT r.* INTO page_resource FROM account_platform.resources r
        WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NOT NULL AND r.access_mode = 'standard' FOR UPDATE;
    SELECT rec.* INTO recovery FROM photobooks.page_recoveries rec
        WHERE rec.page_id = p_page_id AND rec.book_id = p_book_id AND rec.restored_at IS NULL FOR
        UPDATE;
    IF NOT FOUND OR current_page.id IS NULL OR page_resource.id IS NULL THEN
        RAISE EXCEPTION 'photobook page restore denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id WHERE g.resource_id = p_page_id AND g.grantee_id = actor
        AND g.role = 'editor' AND g.revoked_at IS NULL AND s.state = 'active') THEN
        RAISE EXCEPTION 'photobook page restore denied' USING ERRCODE = '42501';
    END IF;
    IF current_book.version <> p_expected_book_version OR current_page.version <>
        p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;
    SELECT count(*) INTO active_count FROM photobooks.pages p JOIN account_platform.resources r ON r.id
        = p.id AND r.deleted_at IS NULL WHERE p.book_id = p_book_id;
    SELECT LEAST(recovery.original_page_order, active_count+1) INTO position;
    SELECT COALESCE(max(p.page_order), 0) INTO maximum_order FROM photobooks.pages p
        WHERE p.book_id = p_book_id;
    offset_order := maximum_order+active_count+2;
    UPDATE photobooks.pages SET page_order = offset_order+maximum_order+1
        WHERE id = p_page_id;
    UPDATE photobooks.pages SET page_order = page_order+offset_order
        WHERE book_id = p_book_id AND id <> p_page_id AND page_order >= position
        AND EXISTS (SELECT 1 FROM account_platform.resources r WHERE r.id = photobooks.pages.id
        AND r.deleted_at IS NULL);
    UPDATE photobooks.pages SET page_order = page_order-offset_order+1, updated_at = clock_timestamp
        (), version = version+1
    WHERE book_id = p_book_id AND id <> p_page_id AND page_order >= offset_order+position;
    UPDATE photobooks.pages SET page_order = position, updated_at = clock_timestamp(), version =
        version+1 WHERE id = p_page_id;
    UPDATE account_platform.resources SET deleted_at = NULL WHERE id = p_page_id;
    UPDATE photobooks.page_recoveries SET restored_at = clock_timestamp(), restored_by = actor
        WHERE page_id = p_page_id AND restored_at IS NULL;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref) VALUES (actor, p_command, 'M01', 'photobook.page.restore', fingerprint,
        p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id) VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.restore',
        p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type) VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id,
        book_revision, 'photobook.page.restored');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.set_photobook_page_access_mode(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_access_mode TEXT,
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
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_access_mode IS NULL OR p_access_mode NOT IN ('inherited', 'private')
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook page access change' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_access_mode, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.access'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook page access command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.owner_id = actor AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page access denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed') FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page access denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.owner_id = actor AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page access denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id AND p.owner_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page access denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    UPDATE photobooks.pages SET access_mode = p_access_mode, updated_at = clock_timestamp(), version
        = version+1
    WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_page_id;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.access', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.access', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.access_changed');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.set_photobook_page_background(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_color TEXT,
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
    updated_content JSONB;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR (p_color IS NOT NULL AND p_color !~ '^#[0-9A-Fa-f]{6}$')
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook background request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, upper(p_color), p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.background'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook background command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;
    IF jsonb_typeof(COALESCE(current_page.content, '{}'::JSONB)) <> 'object' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;

    IF p_color IS NULL THEN
        updated_content := COALESCE(current_page.content, '{}'::JSONB)-'background';
    ELSE
        updated_content := jsonb_set(COALESCE(current_page.content, '{}'::JSONB), '{background}',
            jsonb_build_object('type', 'background', 'color', upper(p_color)), TRUE);
    END IF;
    UPDATE photobooks.pages SET content = updated_content, updated_at = clock_timestamp(), version =
        version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.background', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.background', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.background_set');
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.set_photobook_page_background_choice(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_background JSONB,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    book_resource record;
    current_book record;
    page_resource record;
    current_page record;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    updated_content JSONB;
    book_revision BIGINT;
    background_type TEXT;
    media_id UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook background request' USING ERRCODE = '22023';
    END IF;

    IF p_background IS NOT NULL THEN
        IF jsonb_typeof(p_background) <> 'object' THEN
            RAISE EXCEPTION 'invalid photobook background request'
                USING ERRCODE = '22023';
        END IF;
        background_type := p_background->>'type';
        IF background_type = 'background' THEN
            IF (p_background - 'type' - 'color') <> '{}'::JSONB
                OR COALESCE(p_background->>'color', '') !~ '^#[0-9A-Fa-f]{6}$' THEN
                RAISE EXCEPTION 'invalid photobook background request'
                    USING ERRCODE = '22023';
            END IF;
            p_background := jsonb_set(p_background, '{color}', to_jsonb(upper(p_background->>'color')),
                TRUE);
        ELSIF background_type = 'pattern' THEN
            IF (p_background - 'type' - 'pattern' - 'color' - 'backgroundColor') <> '{}'::JSONB
                OR COALESCE(p_background->>'pattern', '') NOT IN ('dots', 'grid', 'stripes')
                OR COALESCE(p_background->>'color', '') !~ '^#[0-9A-Fa-f]{6}$'
                OR COALESCE(p_background->>'backgroundColor', '') !~ '^#[0-9A-Fa-f]{6}$' THEN
                RAISE EXCEPTION 'invalid photobook background request'
                    USING ERRCODE = '22023';
            END IF;
            p_background := jsonb_set(p_background, '{color}', to_jsonb(upper(p_background->>'color')),
                TRUE);
            p_background := jsonb_set(p_background, '{backgroundColor}', to_jsonb(upper(p_background
                ->>'backgroundColor')), TRUE);
        ELSIF background_type = 'image' THEN
            IF (p_background - 'type' - 'mediaId') <> '{}'::JSONB
                OR NOT COALESCE(pg_input_is_valid(p_background->>'mediaId', 'uuid'), FALSE) THEN
                RAISE EXCEPTION 'invalid photobook background request'
                    USING ERRCODE = '22023';
            END IF;
            media_id := (p_background->>'mediaId')::UUID;
        ELSE
            RAISE EXCEPTION 'invalid photobook background request'
                USING ERRCODE = '22023';
        END IF;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_background, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.background'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook background command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    -- Check mutable asset access after the receipt lookup so a replay of a
    -- committed command still resolves if the source grant changed meanwhile.
    IF background_type = 'image' AND (
        NOT EXISTS (SELECT 1 FROM media_library.media media WHERE media.id = media_id)
        OR NOT app_internal.can_read_resource(p_session_hash, media_id)
    ) THEN
        RAISE EXCEPTION 'photobook background asset denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id
        AND b.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_memberships m ON m.space_id = g.space_id
        AND m.account_id = g.grantee_id
        JOIN account_platform.accounts a ON a.id = m.account_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND a.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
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
        RAISE EXCEPTION 'photobook background denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;
    IF jsonb_typeof(COALESCE(current_page.content, '{}'::JSONB)) <> 'object' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;

    updated_content := COALESCE(current_page.content, '{}'::JSONB);
    IF p_background IS NOT NULL AND background_type = 'image'
        AND NOT app_internal.can_read_resource(p_session_hash, media_id) THEN
        RAISE EXCEPTION 'photobook background asset denied' USING ERRCODE = '42501';
    END IF;
    IF p_background IS NULL THEN
        updated_content := updated_content-'background';
    ELSE
        updated_content := jsonb_set(updated_content, '{background}', p_background, TRUE);
    END IF;
    UPDATE media_library.media_usage_links SET revoked_at = clock_timestamp(), revoked_by = actor
    WHERE consumer_module = 'M01' AND consumer_resource_id = p_page_id
        AND placement_id = p_page_id AND usage_type = 'photobook_page'
        AND revoked_at IS NULL;
    UPDATE photobooks.pages SET content = updated_content, updated_at = clock_timestamp(), version =
        version+1 WHERE id = p_page_id;
    IF p_background IS NOT NULL AND background_type = 'image' THEN
        INSERT INTO media_library.media_usage_links(
            media_id, consumer_module, consumer_resource_id, placement_id, usage_type, created_by
        ) VALUES (media_id, 'M01', p_page_id, p_page_id, 'photobook_page', actor);
    END IF;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.background', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.background', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.background_set');
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.share_and_place_photobook_page_media(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_element_id UUID,
    p_media_id UUID,
    p_variant_id UUID,
    p_share_mode TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    page_mode TEXT;
    audience_count INTEGER;
    grantee UUID;
    space UUID;
    source_version BIGINT;
    shared_media UUID;
    shared_variant UUID;
    share_command UUID;
    placement_command UUID;
    book_revision BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_media_id IS NULL OR p_share_mode IS NULL
        OR p_share_mode NOT IN ('share_existing', 'shared_copy')
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid explicit photobook media sharing decision'
            USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_book_id, p_page_id, p_expected_page_version, p_element_id, p_media_id, p_variant_id,
        p_share_mode, p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.media.share_and_place'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook page media share command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT access_mode INTO page_mode FROM photobooks.pages
    WHERE id = p_page_id AND book_id = p_book_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page not found' USING ERRCODE = '42501';
    END IF;

    SELECT count(*)::INTEGER INTO audience_count FROM account_platform.resource_grants g
    JOIN account_platform.couple_spaces s ON s.id = g.space_id
    WHERE g.resource_id = CASE WHEN page_mode = 'private' THEN p_page_id
        ELSE p_book_id END
        AND g.grantee_id <> actor AND g.role IN ('viewer', 'commenter', 'editor')
        AND g.revoked_at IS NULL AND s.state = 'active';
    IF audience_count <> 1 THEN
        RAISE EXCEPTION 'photobook sharing audience is unavailable or unsupported'
            USING ERRCODE = '42501';
    END IF;

    SELECT g.grantee_id, g.space_id INTO grantee, space FROM account_platform.resource_grants g
    JOIN account_platform.couple_spaces s ON s.id = g.space_id
    WHERE g.resource_id = CASE WHEN page_mode = 'private' THEN p_page_id
        ELSE p_book_id END
        AND g.grantee_id <> actor AND g.role IN ('viewer', 'commenter', 'editor')
        AND g.revoked_at IS NULL AND s.state = 'active'
    ORDER BY g.granted_at, g.id LIMIT 1;

    SELECT r.version INTO source_version FROM account_platform.resources r
        JOIN media_library.media m ON m.id = r.id
    WHERE r.id = p_media_id AND r.owner_id = actor AND r.module = 'M02'
        AND r.kind = 'media'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard';
    IF source_version IS NULL THEN
        RAISE EXCEPTION 'media sharing requires source ownership' USING ERRCODE = '42501';
    END IF;

    share_command := md5('M01:photobook-page-media-share:v1:' || p_share_mode || ':' || p_command::TEXT)::UUID;
    shared_media := app_internal.share_media(
        p_session_hash, share_command, p_media_id, grantee, space, p_share_mode, source_version,
        TRUE, FALSE
    );
    shared_variant := CASE WHEN shared_media = p_media_id THEN p_variant_id
        ELSE NULL END;
    placement_command := md5('M01:photobook-page-media-place:v1:' || p_command::TEXT)::UUID;
    PERFORM app_internal.place_photobook_page_media(
        p_session_hash, placement_command, p_book_id, p_page_id, p_expected_page_version,
        p_element_id,
        shared_media, shared_variant, TRUE
    );
    SELECT version INTO book_revision FROM photobooks.photobooks WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.media.share_and_place', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.media.share_and_place',
        p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.media.shared_and_placed');
    RETURN p_page_id;
END;
$$;

CREATE FUNCTION app_internal.unlink_photobook_page_media(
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
    current_book photobooks.photobooks%ROWTYPE;
    current_page photobooks.pages%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    usage_id UUID;
    usage_command UUID;
    fingerprint TEXT;
    elements JSONB;
    updated_elements JSONB;
    book_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_element_id IS NULL
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook page media unlink' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_book_id, p_page_id, p_expected_page_version, p_element_id, p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.page.media.unlink'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook page media unlink conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook edit denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed') FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook edit denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook edit denied' USING ERRCODE = '42501';
    END IF;

    SELECT p.* INTO current_page FROM photobooks.pages p
    JOIN account_platform.resources r ON r.id = p.id AND r.module = 'M01'
        AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE OF p, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND current_page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE = '42501';
    END IF;
    IF current_page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'stale photobook page version' USING ERRCODE = '40001';
    END IF;

    elements := COALESCE(current_page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE = '22023';
    END IF;
    SELECT u.id INTO usage_id FROM media_library.media_usage_links u
    WHERE u.consumer_module = 'M01' AND u.consumer_resource_id = p_page_id
        AND u.placement_id = p_element_id AND u.usage_type = 'photobook_page'
        AND u.revoked_at IS NULL
        AND EXISTS (
        SELECT 1 FROM jsonb_array_elements(elements) e
        WHERE e->>'id' = p_element_id::TEXT AND e->>'type' = 'image'
        AND e->>'mediaId' = u.media_id::TEXT
        AND COALESCE(e->>'variantId', '') = COALESCE(u.variant_id::TEXT, '')
    )
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook page image not found' USING ERRCODE = '42501';
    END IF;

    IF (SELECT count(*) FROM jsonb_array_elements(elements) e WHERE e->>'id' = p_element_id::TEXT)
        <> 1 THEN
        RAISE EXCEPTION 'Ambiguous image placement' USING ERRCODE = '40001';
    END IF;
    DELETE FROM app_internal.photobook_canvas_element_recovery WHERE expires_at <= clock_timestamp();
    INSERT INTO app_internal.photobook_canvas_element_recovery
    (delete_command_id, actor_id, book_id, page_id, element_id, element_payload, element_ordinal,
        expires_at)
    SELECT p_command, actor, p_book_id, p_page_id, p_element_id, entry.item, entry.ord,
        clock_timestamp()+INTERVAL '30 minutes'
    FROM jsonb_array_elements(elements) WITH ORDINALITY entry(item, ord)
    WHERE entry.item->>'id' = p_element_id::TEXT AND entry.item->>'type' = 'image'
        AND entry.item->>'locked' IS DISTINCT FROM 'true';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Image removal denied' USING ERRCODE = '42501';
    END IF;
    usage_command := md5(p_command::TEXT || ':m02-photobook-page-media-unlink')::UUID;
    PERFORM app_internal.revoke_media_usage_link_by_consumer(
        p_session_hash, usage_command, usage_id, 'M01', p_page_id, p_element_id, TRUE
    );
    SELECT COALESCE(jsonb_agg(e ORDER BY ordinal), '[]'::JSONB) INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(e, ordinal)
    WHERE COALESCE(e->>'id', '') <> p_element_id::TEXT;
    UPDATE photobooks.pages SET content = jsonb_set(current_page.content, '{elements}',
        updated_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_page_id;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.page.media.unlink', fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.page.media.unlink', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.page.media.unlinked');
    RETURN p_page_id;
END;
$$;
