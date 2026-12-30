-- Photobooks / Collaboration

CREATE FUNCTION app_internal.acquire_photobook_element_edit_lease(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID,
    p_element_id UUID,
    p_lease_token_hash TEXT
)
RETURNS TABLE(acquired BOOLEAN, expires_at TIMESTAMP WITH TIME ZONE)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    access_row record;
    current_session_id UUID;
    v_expires_at TIMESTAMPTZ;
BEGIN
    IF p_session_hash IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_element_id IS NULL
        OR p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid photobook element lease request' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO access_row
    FROM app_internal.photobook_collaboration_access(p_session_hash, p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;

    SELECT s.id INTO current_session_id
    FROM account_platform.sessions s
    WHERE s.token_hash = p_session_hash AND s.account_id = access_row.actor_id
        AND s.revoked_at IS NULL AND s.created_at <= statement_timestamp()
        AND s.expires_at > clock_timestamp();
    IF current_session_id IS NULL THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;

    -- Serialize even the first insert, when no row exists yet to lock.
    PERFORM pg_advisory_xact_lock(hashtextextended(
        'm01:element-lease:' || p_page_id::TEXT || ':' || p_element_id::TEXT, 0));

    -- Recheck after waiting so a grant or session revoked during contention cannot acquire.
    SELECT * INTO access_row
    FROM app_internal.photobook_collaboration_access(p_session_hash, p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT s.id INTO current_session_id
    FROM account_platform.sessions s
    WHERE s.token_hash = p_session_hash AND s.account_id = access_row.actor_id
        AND s.revoked_at IS NULL AND s.created_at <= statement_timestamp()
        AND s.expires_at > clock_timestamp();
    IF current_session_id IS NULL THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;

    -- Keep cleanup bounded while reclaiming expired rows left by deleted elements.
    WITH stale AS (
        SELECT lease.page_id, lease.element_id
        FROM photobooks.photobook_element_edit_leases lease
        WHERE lease.expires_at <= clock_timestamp()
        ORDER BY lease.expires_at
        LIMIT 32
        FOR UPDATE SKIP LOCKED
    )
    DELETE FROM photobooks.photobook_element_edit_leases lease
    USING stale
    WHERE lease.page_id = stale.page_id AND lease.element_id = stale.element_id;

    IF NOT EXISTS (
        SELECT 1 FROM photobooks.pages page
        WHERE page.id = p_page_id AND page.book_id = p_book_id
        AND (
        EXISTS (
        SELECT 1 FROM jsonb_array_elements(COALESCE(page.content->'elements', '[]'::JSONB)) item(
        value)
        WHERE item.value->>'id' = p_element_id::TEXT
        AND item.value->>'type' IN ('image', 'text', 'sticker', 'shape')
    )
        OR (EXISTS (
        SELECT 1 FROM app_internal.photobook_canvas_element_recovery recovery
        WHERE recovery.book_id = p_book_id AND recovery.page_id = p_page_id
        AND recovery.element_id = p_element_id AND recovery.actor_id = access_row.actor_id
        AND recovery.expires_at > clock_timestamp()
    ) OR EXISTS (
        SELECT 1 FROM photobooks.canvas_element_copies copied
        WHERE copied.book_id = p_book_id AND copied.page_id = p_page_id
        AND copied.element_id = p_element_id AND copied.actor_id = access_row.actor_id
        AND NOT copied.is_present
    ))
    )
    ) THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;

    DELETE FROM photobooks.photobook_element_edit_leases lease
    WHERE lease.page_id = p_page_id AND lease.element_id = p_element_id
        AND lease.expires_at <= clock_timestamp();

    INSERT INTO photobooks.photobook_element_edit_leases(
        page_id, element_id, actor_id, session_id, lease_token_hash, expires_at
    ) VALUES (
        p_page_id, p_element_id, access_row.actor_id, current_session_id, p_lease_token_hash,
        clock_timestamp()+INTERVAL '15 seconds'
    )
    ON CONFLICT (page_id, element_id) DO UPDATE
    SET expires_at = clock_timestamp()+INTERVAL '15 seconds'
    WHERE photobooks.photobook_element_edit_leases.actor_id = EXCLUDED.actor_id
        AND photobooks.photobook_element_edit_leases.session_id = EXCLUDED.session_id
        AND photobooks.photobook_element_edit_leases.lease_token_hash = EXCLUDED.lease_token_hash
        AND photobooks.photobook_element_edit_leases.expires_at > clock_timestamp()
    RETURNING photobooks.photobook_element_edit_leases.expires_at INTO v_expires_at;

    IF FOUND THEN
        RETURN QUERY SELECT TRUE, v_expires_at;
        RETURN;
    END IF;

    SELECT lease.expires_at INTO v_expires_at
    FROM photobooks.photobook_element_edit_leases lease
    WHERE lease.page_id = p_page_id AND lease.element_id = p_element_id;
    IF v_expires_at IS NULL OR v_expires_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'photobook element lease changed unexpectedly'
            USING ERRCODE = '40001';
    END IF;
    RETURN QUERY SELECT FALSE, v_expires_at;
END;
$_$;

CREATE FUNCTION app_internal.apply_photobook_collaboration_generation(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID,
    p_update_hash TEXT,
    p_update_bytes BYTEA,
    p_title TEXT,
    p_text TEXT,
    p_generation BIGINT
)
RETURNS TABLE(revision BIGINT, inserted BOOLEAN)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_book_id::TEXT || ':' || p_page_id::TEXT, 0));
    IF p_generation IS NULL OR p_generation IS DISTINCT FROM
    app_internal.read_photobook_collaboration_generation(p_session_hash, p_book_id, p_page_id) THEN
        RAISE EXCEPTION 'stale collaboration generation' USING ERRCODE = '40001';
    END IF;
    RETURN QUERY SELECT * FROM app_internal.apply_photobook_collaboration_update(
        p_session_hash, p_book_id, p_page_id,
        CASE WHEN p_generation = 1 THEN p_update_hash ELSE
        encode(sha256(convert_to(p_page_id::TEXT || ':' || p_generation::TEXT || ':' ||
        p_update_hash, 'UTF8')), 'hex') END,
        p_update_bytes, p_title, p_text);
END;
$$;

CREATE FUNCTION app_internal.apply_photobook_collaboration_update(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID,
    p_update_hash TEXT,
    p_update_bytes BYTEA,
    p_title TEXT,
    p_text TEXT
)
RETURNS TABLE(revision BIGINT, inserted BOOLEAN)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    access_row record;
    document_row photobooks.photobook_collaboration_documents%ROWTYPE;
    stored_revision BIGINT;
    did_insert BOOLEAN;
    page_content JSONB;
    target_ordinal BIGINT;
    updated_elements JSONB;
    changed INTEGER;
BEGIN
    IF p_title IS NULL OR btrim(p_title) = '' OR p_text IS NULL THEN
        RAISE EXCEPTION 'invalid collaboration page state' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,
        p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(p_book_id::TEXT || ':' || p_page_id::TEXT, 0));
    SELECT * INTO document_row FROM photobooks.photobook_collaboration_documents d
    WHERE d.book_id = p_book_id AND d.page_id = p_page_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'collaboration document not initialized' USING ERRCODE = '40001';
    END IF;
    SELECT s.revision, s.inserted INTO stored_revision, did_insert
    FROM app_internal.store_photobook_collaboration_update(
        p_session_hash, p_book_id, p_page_id, p_update_hash, p_update_bytes
    ) s;
    IF NOT did_insert THEN
        RETURN QUERY SELECT stored_revision, FALSE;
        RETURN;
    END IF;
    SELECT p.content INTO page_content FROM photobooks.pages p JOIN photobooks.photobooks b ON b.id
        = p.book_id
    JOIN account_platform.resources r ON r.id = p.id AND r.deleted_at IS NULL
    WHERE p.id = p_page_id AND p.book_id = p_book_id AND b.status = 'draft' FOR UPDATE OF p;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE = '42501';
    END IF;
    SELECT e.ordinality INTO target_ordinal
    FROM jsonb_array_elements(page_content->'elements') WITH ORDINALITY e(value, ordinality)
    WHERE e.value->>'type' = 'text' AND e.value->>'id' = document_row.text_element_id
        ORDER BY e.ordinality LIMIT 1;
    SELECT COALESCE(jsonb_agg(
        CASE WHEN e.ordinality = target_ordinal
        THEN jsonb_set(e.value, '{text}', to_jsonb(p_text), TRUE)
        ELSE e.value END ORDER BY e.ordinality
    ), '[]'::JSONB) INTO updated_elements
    FROM jsonb_array_elements(page_content->'elements') WITH ORDINALITY e(value, ordinality);
    IF target_ordinal IS NULL THEN
        updated_elements := updated_elements || jsonb_build_array(jsonb_build_object(
            'id', document_row.text_element_id, 'type', 'text', 'text', p_text, 'role', 'body'
        ));
    END IF;
    UPDATE photobooks.pages p SET title = p_title,
        content = jsonb_set(page_content, '{elements}', updated_elements, TRUE), version = p.version
        +1
    WHERE p.id = p_page_id AND p.book_id = p_book_id;
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 1 THEN
        RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE = '42501';
    END IF;
    UPDATE photobooks.photobooks b SET version = b.version+1, updated_at = clock_timestamp()
    WHERE b.id = p_book_id AND b.status = 'draft';
    UPDATE photobooks.photobook_collaboration_documents d SET updated_at = clock_timestamp()
    WHERE d.book_id = p_book_id AND d.page_id = p_page_id;
    RETURN QUERY SELECT stored_revision, TRUE;
END;
$$;

CREATE FUNCTION app_internal.archive_photobook_collaboration_generation()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NEW.collaboration_generation <> OLD.collaboration_generation+1 THEN
        RAISE EXCEPTION 'invalid collaboration generation transition'
            USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(NEW.book_id::TEXT || ':' || NEW.id::TEXT, 0));
    INSERT INTO photobooks.photobook_collaboration_archives(page_id, generation, document, updates)
    SELECT OLD.id, OLD.collaboration_generation,
        (SELECT to_jsonb(d) FROM photobooks.photobook_collaboration_documents d
        WHERE d.page_id = OLD.id),
        COALESCE((SELECT jsonb_agg(to_jsonb(u) ORDER BY u.id)
        FROM photobooks.photobook_collaboration_updates u WHERE u.page_id = OLD.id), '[]'::JSONB);
    DELETE FROM photobooks.photobook_collaboration_updates WHERE page_id = OLD.id;
    DELETE FROM photobooks.photobook_collaboration_documents WHERE page_id = OLD.id;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.bind_photobook_ticket_generation()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM pg_advisory_xact_lock(hashtextextended(NEW.book_id::TEXT || ':' || NEW.page_id::TEXT, 0));
    SELECT p.collaboration_generation INTO NEW.generation FROM photobooks.pages p
    WHERE p.id = NEW.page_id AND p.book_id = NEW.book_id;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.issue_photobook_collaboration_ticket(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID,
    p_ticket_hash TEXT
)
RETURNS TIMESTAMP WITH TIME ZONE
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    access_row record;
    ticket_expiry TIMESTAMPTZ;
BEGIN
    IF p_session_hash !~ '^[0-9a-f]{64}$' OR p_ticket_hash !~ '^[0-9a-f]{64}$'
        OR p_book_id IS NULL OR p_page_id IS NULL THEN
        RAISE EXCEPTION 'invalid collaboration ticket' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,
        p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE = '42501';
    END IF;
    WITH expired AS (
        SELECT token_hash FROM photobooks.photobook_collaboration_tickets
        WHERE expires_at <= statement_timestamp() OR revoked_at IS NOT NULL
        ORDER BY expires_at, token_hash LIMIT 100 FOR UPDATE SKIP LOCKED
    )
    DELETE FROM photobooks.photobook_collaboration_tickets t USING expired e
        WHERE t.token_hash = e.token_hash;
    ticket_expiry := statement_timestamp()+INTERVAL '10 minutes';
    INSERT INTO photobooks.photobook_collaboration_tickets(token_hash, session_hash, book_id,
        page_id, expires_at)
    VALUES (p_ticket_hash, p_session_hash, p_book_id, p_page_id, ticket_expiry);
    RETURN ticket_expiry;
END;
$_$;

CREATE FUNCTION app_internal.issue_photobook_generation_ticket(TEXT, UUID, UUID, TEXT)
RETURNS TABLE(expires_at TIMESTAMP WITH TIME ZONE, generation BIGINT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    expiry TIMESTAMPTZ;
BEGIN
    expiry := app_internal.issue_photobook_collaboration_ticket($1, $2, $3, $4);
    RETURN QUERY SELECT expiry, t.generation FROM photobooks.photobook_collaboration_tickets t
        WHERE t.token_hash = $4;
END;
$_$;

CREATE FUNCTION app_internal.issue_photobook_presence_ticket(
    p_session_hash TEXT,
    p_book_id UUID,
    p_ticket_hash TEXT
)
RETURNS TIMESTAMP WITH TIME ZONE
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    ticket_expiry TIMESTAMPTZ;
BEGIN
    IF p_session_hash !~ '^[0-9a-f]{64}$' OR p_ticket_hash !~ '^[0-9a-f]{64}$'
        OR p_book_id IS NULL THEN
        RAISE EXCEPTION 'invalid Photobook presence ticket' USING ERRCODE = '22023';
    END IF;
    IF app_internal.session_actor(p_session_hash) IS NULL
        OR NOT app_internal.can_read_resource(p_session_hash, p_book_id)
        OR NOT EXISTS (
        SELECT 1 FROM photobooks.photobooks b
        JOIN account_platform.resources r ON r.id = b.id AND r.deleted_at IS NULL
        WHERE b.id = p_book_id AND b.status NOT IN ('trashed', 'deleted')
    ) THEN
        RAISE EXCEPTION 'Photobook presence denied' USING ERRCODE = '42501';
    END IF;

    WITH expired AS (
        SELECT token_hash FROM photobooks.photobook_presence_tickets
        WHERE expires_at <= statement_timestamp() OR revoked_at IS NOT NULL
        ORDER BY expires_at, token_hash LIMIT 100 FOR UPDATE SKIP LOCKED
    )
    DELETE FROM photobooks.photobook_presence_tickets t USING expired e
    WHERE t.token_hash = e.token_hash;

    ticket_expiry := statement_timestamp()+INTERVAL '10 minutes';
    INSERT INTO photobooks.photobook_presence_tickets(token_hash, session_hash, book_id, expires_at)
    VALUES (p_ticket_hash, p_session_hash, p_book_id, ticket_expiry);
    RETURN ticket_expiry;
END;
$_$;

CREATE FUNCTION app_internal.notify_photobook_presence_access_changed()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    resource_key UUID;
    relevant BOOLEAN := TRUE;
BEGIN
    IF TG_TABLE_NAME = 'resource_grants' THEN
        resource_key := CASE WHEN TG_OP = 'DELETE' THEN OLD.resource_id
            ELSE NEW.resource_id END;
        relevant := EXISTS (SELECT 1 FROM account_platform.resources r
            WHERE r.id = resource_key AND r.module = 'M01')
            OR EXISTS (SELECT 1 FROM photobooks.pages p WHERE p.id = resource_key);
    ELSIF TG_TABLE_NAME = 'profile_field_grants' THEN
        relevant := CASE WHEN TG_OP = 'DELETE' THEN OLD.field ELSE NEW.field END IN ('display_name',
            'avatar_ref');
    END IF;
    IF relevant THEN
        PERFORM pg_catalog.pg_notify('photobook_presence_access_changed', 'refresh');
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.photobook_collaboration_access(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID
)
RETURNS TABLE(actor_id UUID, can_read BOOLEAN, can_write BOOLEAN)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT caller.actor,
        app_internal.can_read_resource(p_session_hash, b.id)
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id),
        app_internal.can_read_resource(p_session_hash, b.id)
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id)
        AND b.status = 'draft'
        AND (br.owner_id = caller.actor
        OR (p.access_mode = 'inherited' AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = b.id AND g.grantee_id = caller.actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ))
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p.id AND g.grantee_id = caller.actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ))
    FROM photobooks.photobooks b
    JOIN account_platform.resources br ON br.id = b.id AND br.deleted_at IS NULL
    JOIN photobooks.pages p ON p.id = p_page_id AND p.book_id = b.id
    JOIN account_platform.resources pr ON pr.id = p.id AND pr.deleted_at IS NULL
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
    WHERE b.id = p_book_id AND caller.actor IS NOT NULL AND b.status NOT IN ('archived', 'trashed');
$$;

CREATE FUNCTION app_internal.read_photobook_collaboration_document(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID
)
RETURNS TABLE(base_title TEXT, base_text TEXT, text_element_id TEXT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    access_row record;
    initial_title TEXT;
    initial_text TEXT;
    initial_element_id TEXT;
BEGIN
    SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,
        p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(p_book_id::TEXT || ':' || p_page_id::TEXT, 0));
    SELECT p.title,
        COALESCE((SELECT e.value->>'text' FROM jsonb_array_elements(p.content->'elements') WITH
        ORDINALITY e(value, ordinality)
        WHERE e.value->>'type' = 'text' AND e.value->>'role' IS DISTINCT
        FROM 'canvas' ORDER BY e.ordinality LIMIT 1), ''),
        COALESCE((SELECT e.value->>'id' FROM jsonb_array_elements(p.content->'elements') WITH
        ORDINALITY e(value, ordinality)
        WHERE e.value->>'type' = 'text' AND e.value->>'role' IS DISTINCT
        FROM 'canvas' ORDER BY e.ordinality LIMIT 1), gen_random_uuid()::TEXT)
    INTO initial_title, initial_text, initial_element_id
    FROM photobooks.pages p JOIN photobooks.photobooks b ON b.id = p.book_id
    JOIN account_platform.resources r ON r.id = p.id AND r.deleted_at IS NULL
    WHERE p.id = p_page_id AND p.book_id = p_book_id AND b.status = 'draft';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE = '42501';
    END IF;
    INSERT INTO photobooks.photobook_collaboration_documents(book_id, page_id, base_title, base_text,
        text_element_id)
    VALUES (p_book_id, p_page_id, initial_title, initial_text, initial_element_id)
    ON CONFLICT(page_id) DO NOTHING;
    RETURN QUERY SELECT d.base_title, d.base_text, d.text_element_id
    FROM photobooks.photobook_collaboration_documents d
    WHERE d.book_id = p_book_id AND d.page_id = p_page_id;
END;
$$;

CREATE FUNCTION app_internal.read_photobook_collaboration_updates(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID
)
RETURNS TABLE(revision BIGINT, update_bytes BYTEA)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    access_row record;
BEGIN
    SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,
        p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY SELECT u.id, u.update_bytes FROM photobooks.photobook_collaboration_updates u
    WHERE u.book_id = p_book_id AND u.page_id = p_page_id ORDER BY u.id;
END;
$$;

CREATE FUNCTION app_internal.read_photobook_presence_projection(
    p_viewer_session_hash TEXT,
    p_target_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID
)
RETURNS TABLE(actor_id UUID, display_name TEXT, page_order INTEGER, page_title TEXT)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    viewer_id UUID;
    target_id UUID;
    shared_space UUID;
BEGIN
    IF p_viewer_session_hash !~ '^[0-9a-f]{64}$'
        OR p_target_session_hash !~ '^[0-9a-f]{64}$'
        OR p_book_id IS NULL OR p_page_id IS NULL THEN
        RAISE EXCEPTION 'invalid Photobook presence projection' USING ERRCODE = '22023';
    END IF;
    viewer_id := app_internal.session_actor(p_viewer_session_hash);
    target_id := app_internal.session_actor(p_target_session_hash);
    IF viewer_id IS NULL OR target_id IS NULL
        OR NOT app_internal.can_read_resource(p_viewer_session_hash, p_book_id)
        OR NOT app_internal.can_read_resource(p_target_session_hash, p_book_id)
        OR NOT EXISTS (SELECT 1 FROM photobooks.pages p WHERE p.id = p_page_id
        AND p.book_id = p_book_id) THEN
        RETURN;
    END IF;

    IF viewer_id = target_id THEN
        SELECT p.display_name INTO display_name
        FROM account_platform.profiles p JOIN account_platform.accounts a ON a.id = p.user_id
            AND a.state = 'active'
        WHERE p.user_id = target_id;
    ELSE
        SELECT viewer_membership.space_id INTO shared_space
        FROM account_platform.couple_memberships viewer_membership
        JOIN account_platform.couple_memberships target_membership
        ON target_membership.space_id = viewer_membership.space_id
        JOIN account_platform.couple_spaces s ON s.id = viewer_membership.space_id
            AND s.state = 'active'
        WHERE viewer_membership.account_id = viewer_id
            AND target_membership.account_id = target_id
        LIMIT 1;
        IF shared_space IS NOT NULL THEN
            SELECT p.display_name INTO display_name
            FROM account_platform.profile_field_grants g
            JOIN account_platform.profiles p ON p.user_id = g.profile_id
            JOIN account_platform.accounts target_account ON target_account.id = p.user_id
                AND target_account.state = 'active'
            WHERE g.profile_id = target_id AND g.field = 'display_name'
                AND g.grantee_id = viewer_id AND g.space_id = shared_space
                AND g.revoked_at IS NULL;
        END IF;
    END IF;

    page_order := NULL;
    page_title := NULL;
    IF app_internal.can_read_photobook_page(p_viewer_session_hash, p_book_id, p_page_id) THEN
        SELECT p.page_order, p.title INTO page_order, page_title
        FROM photobooks.pages p WHERE p.id = p_page_id AND p.book_id = p_book_id;
    END IF;
    actor_id := target_id;
    RETURN NEXT;
END;
$_$;

CREATE FUNCTION app_internal.release_photobook_element_edit_lease(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID,
    p_element_id UUID,
    p_lease_token_hash TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    access_row record;
    current_session_id UUID;
BEGIN
    IF p_session_hash IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_element_id IS NULL
        OR p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid photobook element lease request' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO access_row
    FROM app_internal.photobook_collaboration_access(p_session_hash, p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT s.id INTO current_session_id
    FROM account_platform.sessions s
    WHERE s.token_hash = p_session_hash AND s.account_id = access_row.actor_id
        AND s.revoked_at IS NULL AND s.created_at <= statement_timestamp()
        AND s.expires_at > clock_timestamp();
    IF current_session_id IS NULL THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(
        'm01:element-lease:' || p_page_id::TEXT || ':' || p_element_id::TEXT, 0));
    SELECT * INTO access_row
    FROM app_internal.photobook_collaboration_access(p_session_hash, p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT s.id INTO current_session_id
    FROM account_platform.sessions s
    WHERE s.token_hash = p_session_hash AND s.account_id = access_row.actor_id
        AND s.revoked_at IS NULL AND s.created_at <= statement_timestamp()
        AND s.expires_at > clock_timestamp();
    IF current_session_id IS NULL THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;
    DELETE FROM photobooks.photobook_element_edit_leases lease
    WHERE lease.page_id = p_page_id AND lease.element_id = p_element_id
        AND lease.actor_id = access_row.actor_id AND lease.session_id = current_session_id
        AND lease.lease_token_hash = p_lease_token_hash;
    RETURN FOUND;
END;
$_$;

CREATE FUNCTION app_internal.renew_photobook_element_edit_lease(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID,
    p_element_id UUID,
    p_lease_token_hash TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    access_row record;
    current_session_id UUID;
BEGIN
    IF p_session_hash IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_element_id IS NULL
        OR p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid photobook element lease request' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO access_row
    FROM app_internal.photobook_collaboration_access(p_session_hash, p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT s.id INTO current_session_id
    FROM account_platform.sessions s
    WHERE s.token_hash = p_session_hash AND s.account_id = access_row.actor_id
        AND s.revoked_at IS NULL AND s.created_at <= statement_timestamp()
        AND s.expires_at > clock_timestamp();
    IF current_session_id IS NULL THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(
        'm01:element-lease:' || p_page_id::TEXT || ':' || p_element_id::TEXT, 0));
    SELECT * INTO access_row
    FROM app_internal.photobook_collaboration_access(p_session_hash, p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;
    SELECT s.id INTO current_session_id
    FROM account_platform.sessions s
    WHERE s.token_hash = p_session_hash AND s.account_id = access_row.actor_id
        AND s.revoked_at IS NULL AND s.created_at <= statement_timestamp()
        AND s.expires_at > clock_timestamp();
    IF current_session_id IS NULL THEN
        RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE = '42501';
    END IF;
    UPDATE photobooks.photobook_element_edit_leases lease
    SET expires_at = clock_timestamp()+INTERVAL '15 seconds'
    WHERE lease.page_id = p_page_id AND lease.element_id = p_element_id
        AND lease.actor_id = access_row.actor_id AND lease.session_id = current_session_id
        AND lease.lease_token_hash = p_lease_token_hash
        AND lease.expires_at > clock_timestamp()
        AND EXISTS (
        SELECT 1
        FROM photobooks.pages page
        WHERE page.id = p_page_id AND page.book_id = p_book_id
        AND (
        EXISTS (
        SELECT 1 FROM jsonb_array_elements(COALESCE(page.content->'elements', '[]'::JSONB)) item(
        value)
        WHERE item.value->>'id' = p_element_id::TEXT
        AND item.value->>'type' IN ('image', 'text', 'sticker', 'shape')
    )
        OR (EXISTS (
        SELECT 1 FROM app_internal.photobook_canvas_element_recovery recovery
        WHERE recovery.book_id = p_book_id AND recovery.page_id = p_page_id
        AND recovery.element_id = p_element_id AND recovery.actor_id = access_row.actor_id
        AND recovery.expires_at > clock_timestamp()
    ) OR EXISTS (
        SELECT 1 FROM photobooks.canvas_element_copies copied
        WHERE copied.book_id = p_book_id AND copied.page_id = p_page_id
        AND copied.element_id = p_element_id AND copied.actor_id = access_row.actor_id
        AND NOT copied.is_present
    ))
    )
    );
    RETURN FOUND;
END;
$_$;

CREATE FUNCTION app_internal.resolve_photobook_presence_ticket(
    p_ticket_hash TEXT,
    p_book_id UUID
)
RETURNS TABLE(session_hash TEXT, actor_id UUID)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT t.session_hash, app_internal.session_actor(t.session_hash)
    FROM photobooks.photobook_presence_tickets t
    WHERE t.token_hash = p_ticket_hash AND t.book_id = p_book_id
        AND t.revoked_at IS NULL AND t.expires_at > statement_timestamp()
        AND app_internal.session_actor(t.session_hash) IS NOT NULL
        AND app_internal.can_read_resource(t.session_hash, t.book_id)
$$;

CREATE FUNCTION app_internal.set_photobook_copy_presence(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_copy_command UUID,
    p_expected_history_version BIGINT,
    p_is_present BOOLEAN,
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
    v_prior app_internal.command_receipts%ROWTYPE;
    v_replay BOOLEAN;
    v_fingerprint TEXT;
    v_copy photobooks.canvas_element_copies%ROWTYPE;
    v_resource account_platform.resources%ROWTYPE;
    v_page photobooks.pages%ROWTYPE;
    v_elements JSONB;
    v_current JSONB;
    v_updated JSONB;
    v_count INTEGER;
    v_ordinal BIGINT;
    v_media UUID;
    v_variant UUID;
    v_media_owner UUID;
    v_usage record;
    v_revision BIGINT;
BEGIN
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'copy history denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_copy_command IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_expected_history_version IS NULL OR p_expected_history_version < 1
        OR p_is_present IS NULL OR p_confirmed IS DISTINCT FROM TRUE
        OR p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid copy history' USING ERRCODE = '22023';
    END IF;
    SELECT id, expires_at INTO v_session, v_session_expiry FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor AND revoked_at IS NULL
        AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy history denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::TEXT || ':' || p_command::TEXT, 0));
    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id,
        p_expected_page_version, p_copy_command, p_expected_history_version, p_is_present,
        p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    v_replay := FOUND;
    IF v_replay AND (v_prior.module <> 'M01' OR v_prior.action <> 'photobook.canvas_copy.presence'
        OR v_prior.request_hash <> v_fingerprint) THEN
        RAISE EXCEPTION 'copy history command conflict' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_copy FROM photobooks.canvas_element_copies
    WHERE command_id = p_copy_command AND actor_id = v_actor AND book_id = p_book_id
        AND page_id = p_page_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy history denied' USING ERRCODE = '42501';
    END IF;
    IF NOT v_replay THEN
        SELECT expires_at INTO v_lease_expiry FROM photobooks.photobook_element_edit_leases
        WHERE page_id = p_page_id AND element_id = v_copy.element_id
            AND actor_id = v_actor
            AND session_id = v_session AND lease_token_hash = p_lease_token_hash
            AND expires_at > clock_timestamp() FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'copy history lease denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT * INTO v_resource FROM account_platform.resources
    WHERE id = p_book_id AND module = 'M01' AND kind = 'photobook'
        AND deleted_at IS NULL AND access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy history denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM photobooks.photobooks WHERE id = p_book_id AND status IN ('draft', 'published')
        FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy history denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = p_page_id
        AND module = 'M01' AND kind = 'page'
        AND deleted_at IS NULL AND access_mode = 'standard' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy history denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_page FROM photobooks.pages WHERE id = p_page_id
        AND book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'copy history denied' USING ERRCODE = '42501';
    END IF;
    IF v_resource.owner_id <> v_actor AND (NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = v_actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) OR (v_page.access_mode = 'private' AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = v_actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ))) THEN
        RAISE EXCEPTION 'copy history denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_copy FROM photobooks.canvas_element_copies WHERE command_id = p_copy_command FOR
        UPDATE;

    -- Redo restores the frozen copy, independent of later source edits/deletion.
    -- Its destination audience and linked media must still be authorized now.
    IF p_is_present AND v_copy.element_payload->>'type' = 'image' THEN
        v_media := (v_copy.element_payload->>'mediaId')::UUID;
        v_variant := (v_copy.element_payload->>'variantId')::UUID;
        SELECT r.owner_id INTO v_media_owner FROM account_platform.resources r
        JOIN media_library.media m ON m.id = r.id
        WHERE r.id = v_media AND r.module = 'M02' AND r.kind = 'media'
            AND r.deleted_at IS NULL AND r.access_mode = 'standard'
            AND app_internal.can_read_resource(p_session_hash, r.id) FOR SHARE OF r;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'copy history media denied' USING ERRCODE = '42501';
        END IF;
        IF v_variant IS NOT NULL THEN
            PERFORM 1 FROM media_library.media_variants WHERE id = v_variant
                AND media_id = v_media AND state = 'ready' FOR SHARE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'copy history variant denied' USING ERRCODE = '42501';
            END IF;
        END IF;
        IF EXISTS (
            SELECT 1 FROM (
            SELECT v_resource.owner_id AS id UNION SELECT g.grantee_id
            FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            WHERE g.resource_id = CASE WHEN v_page.access_mode = 'private' THEN p_page_id
            ELSE p_book_id END
            AND g.role IN ('viewer', 'commenter', 'editor') AND g.revoked_at IS NULL
            AND s.state = 'active'
        ) audience WHERE audience.id <> v_media_owner AND NOT EXISTS (
            SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s
            ON s.id = g.space_id
            WHERE g.resource_id = v_media AND g.grantee_id = audience.id
            AND g.role IN ('viewer', 'commenter', 'editor') AND g.revoked_at IS NULL
            AND s.state = 'active'
        )
        ) THEN
            RAISE EXCEPTION 'copy history media audience denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF v_session_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'copy history session expired' USING ERRCODE = '42501';
    END IF;
    IF v_replay THEN
        RETURN v_prior.result_ref;
    END IF;
    IF v_page.version <> p_expected_page_version OR v_copy.history_version <>
        p_expected_history_version
        OR v_copy.is_present = p_is_present THEN
        RAISE EXCEPTION 'stale copy history' USING ERRCODE = '40001';
    END IF;
    v_elements := v_page.content->'elements';
    IF jsonb_typeof(v_elements) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'invalid copy history page' USING ERRCODE = '22023';
    END IF;
    SELECT count(*), min(ord), (jsonb_agg(item ORDER BY ord)->0) INTO v_count, v_ordinal, v_current
    FROM jsonb_array_elements(v_elements) WITH ORDINALITY entry(item, ord)
    WHERE item->>'id' = v_copy.element_id::TEXT;
    IF p_is_present THEN
        IF v_count <> 0 THEN
            RAISE EXCEPTION 'copy history target already exists' USING ERRCODE = '40001';
        END IF;
        SELECT ord INTO v_ordinal FROM jsonb_array_elements(v_elements) WITH ORDINALITY entry(item,
            ord)
        WHERE item->>'id' = v_copy.next_element_id::TEXT;
        IF v_ordinal IS NULL THEN
            SELECT ord+1 INTO v_ordinal FROM jsonb_array_elements(v_elements) WITH ORDINALITY entry(
                item, ord)
            WHERE item->>'id' = v_copy.previous_element_id::TEXT;
        END IF;
        v_ordinal := COALESCE(v_ordinal, jsonb_array_length(v_elements)+1);
        UPDATE photobooks.canvas_element_copies SET restore_ordinal = v_ordinal
            WHERE command_id = p_copy_command;
        SELECT jsonb_agg(item ORDER BY position) INTO v_updated FROM (
            SELECT item, ord*2 AS position FROM jsonb_array_elements(v_elements) WITH ORDINALITY
            entry(item, ord)
            UNION ALL SELECT v_copy.element_payload, v_ordinal*2-1
        ) restored;
        IF v_media IS NOT NULL THEN
            PERFORM app_internal.register_media_usage_link(p_session_hash,
                md5(p_command::TEXT || ':m02-copy-redo')::UUID, v_media, v_variant, 'M01', p_page_id,
                v_copy.element_id, 'photobook_page', TRUE);
        END IF;
    ELSE
        IF v_count <> 1 OR v_current IS DISTINCT FROM v_copy.element_payload THEN
            RAISE EXCEPTION 'copy history target changed' USING ERRCODE = '40001';
        END IF;
        UPDATE photobooks.canvas_element_copies SET
        previous_element_id = CASE WHEN v_ordinal > 1 THEN (v_elements->(v_ordinal::INTEGER-2)->>
            'id')::UUID END,
            next_element_id = (v_elements->v_ordinal::INTEGER->>'id')::UUID,
            restore_ordinal = v_ordinal WHERE command_id = p_copy_command;
        -- A copied locked element can undo its own creation. Unlock only this exact
        -- actor-owned frozen payload inside the same transaction before removal.
        IF v_current->>'locked' = 'true' THEN
            UPDATE photobooks.pages SET content = jsonb_set(content,
                ARRAY['elements', (v_ordinal-1)::TEXT, 'locked'], 'false'::JSONB)
                WHERE id = p_page_id;
        END IF;
        SELECT COALESCE(jsonb_agg(item ORDER BY ord), '[]'::JSONB) INTO v_updated
        FROM jsonb_array_elements(v_elements) WITH ORDINALITY entry(item, ord)
        WHERE item->>'id' <> v_copy.element_id::TEXT;
        FOR v_usage IN SELECT id FROM media_library.media_usage_links
            WHERE consumer_module = 'M01'
            AND consumer_resource_id = p_page_id AND placement_id = v_copy.element_id
            AND revoked_at IS NULL ORDER BY id
        LOOP
            PERFORM app_internal.revoke_media_usage_link_by_consumer(p_session_hash,
                md5(p_command::TEXT || ':' || v_usage.id::TEXT)::UUID, v_usage.id, 'M01', p_page_id,
                v_copy.element_id, TRUE);
        END LOOP;
    END IF;
    UPDATE photobooks.pages SET content = jsonb_set(content, '{elements}', v_updated),
        version = version+1, updated_at = clock_timestamp() WHERE id = p_page_id;
    UPDATE photobooks.canvas_element_copies SET is_present = p_is_present, history_version =
        history_version+1
    WHERE command_id = p_copy_command;
    UPDATE photobooks.photobooks SET status = 'draft', version = version+1, updated_at =
        clock_timestamp()
    WHERE id = p_book_id RETURNING version INTO v_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id IN (p_book_id, p_page_id);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M01', 'photobook.canvas_copy.presence', v_fingerprint, p_page_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M01', 'photobook.canvas_copy.presence',
        p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M01', p_book_id, v_revision,
        'photobook.canvas.copy_presence_changed');
    IF v_session_expiry <= clock_timestamp() OR v_lease_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'copy history session or lease expired' USING ERRCODE = '42501';
    END IF;
    RETURN p_page_id;
END;
$_$;

CREATE FUNCTION app_internal.store_photobook_collaboration_update(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID,
    p_update_hash TEXT,
    p_update_bytes BYTEA
)
RETURNS TABLE(revision BIGINT, inserted BOOLEAN)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    access_row record;
    stored_id BIGINT;
    was_inserted BOOLEAN;
    v_command_id UUID;
    fingerprint TEXT;
    prior app_internal.command_receipts%ROWTYPE;
BEGIN
    IF p_session_hash IS NULL OR p_update_hash !~ '^[0-9a-f]{64}$'
        OR p_update_bytes IS NULL OR octet_length(p_update_bytes) NOT BETWEEN 1
        AND 1048576 THEN
        RAISE EXCEPTION 'invalid collaboration update' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,
        p_book_id, p_page_id);
    IF NOT FOUND OR NOT access_row.can_write THEN
        RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE = '42501';
    END IF;
    v_command_id := (
        substr(p_update_hash, 1, 8) || '-' || substr(p_update_hash, 9, 4) || '-4' || substr(
        p_update_hash, 14, 3) ||
        '-8' || substr(p_update_hash, 18, 3) || '-' || substr(p_update_hash, 21, 12)
    )::UUID;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_page_id, p_update_hash)::TEXT,
        'UTF8')), 'hex');
    PERFORM pg_advisory_xact_lock(hashtextextended(access_row.actor_id::TEXT || ':' || v_command_id::TEXT,
        0));
    SELECT * INTO prior FROM app_internal.command_receipts r
    WHERE r.actor_id = access_row.actor_id AND r.command_id = v_command_id;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.collaboration.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook collaboration update conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN QUERY SELECT u.id, FALSE FROM photobooks.photobook_collaboration_updates u
        WHERE u.page_id = p_page_id AND u.update_hash = p_update_hash;
        RETURN;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (access_row.actor_id, v_command_id, 'M01', 'photobook.collaboration.update', fingerprint,
        p_page_id);
    INSERT INTO photobooks.photobook_collaboration_updates(book_id, page_id, actor_id, update_hash,
        update_bytes)
    VALUES (p_book_id, p_page_id, access_row.actor_id, p_update_hash, p_update_bytes)
    ON CONFLICT(page_id, update_hash) DO NOTHING RETURNING id INTO stored_id;
    was_inserted := FOUND;
    IF stored_id IS NULL THEN
        SELECT u.id INTO stored_id FROM photobooks.photobook_collaboration_updates u
        WHERE u.page_id = p_page_id AND u.update_hash = p_update_hash;
    ELSE
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), access_row.actor_id, v_command_id, 'M01',
            'photobook.collaboration.update', p_page_id);
        INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
            source_revision, event_type)
        VALUES (gen_random_uuid(), access_row.actor_id, v_command_id, 'M01', p_page_id, stored_id,
            'photobook.collaboration.updated');
    END IF;
    RETURN QUERY SELECT stored_id, was_inserted;
END;
$_$;

CREATE FUNCTION app_internal.read_photobook_collaboration_generation(TEXT, UUID, UUID)
RETURNS BIGINT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
    SELECT p.collaboration_generation FROM photobooks.pages p
    CROSS JOIN LATERAL app_internal.photobook_collaboration_access($1, $2, $3) a
    WHERE p.id = $3 AND p.book_id = $2 AND a.can_write
$_$;

CREATE FUNCTION app_internal.read_photobook_presence_selection(
    p_session_hash TEXT,
    p_book_id UUID,
    p_page_id UUID,
    p_element_id UUID
)
RETURNS TABLE(element_type TEXT, element_position INTEGER)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT visible.element_type, visible.position
    FROM (
        SELECT element.value->>'id' AS element_id,
        element.value->>'type' AS element_type,
        row_number() OVER (ORDER BY element.ordinality)::INT AS position
        FROM photobooks.pages page
        CROSS JOIN LATERAL jsonb_array_elements(COALESCE(page.content->'elements', '[]'::JSONB))
        WITH ORDINALITY AS element(value, ordinality)
        WHERE page.id = p_page_id AND page.book_id = p_book_id
        AND element.value->>'hidden' IS DISTINCT FROM 'true'
    ) visible
    CROSS JOIN LATERAL app_internal.photobook_collaboration_access(
        p_session_hash, p_book_id, p_page_id
    ) access
    WHERE access.can_write
        AND visible.element_id = p_element_id::TEXT
        AND visible.element_type IN ('image', 'text', 'shape', 'sticker')
    LIMIT 1
$$;

CREATE FUNCTION app_internal.resolve_photobook_collaboration_ticket(
    p_ticket_hash TEXT,
    p_book_id UUID,
    p_page_id UUID
)
RETURNS TABLE(session_hash TEXT, actor_id UUID, can_read BOOLEAN, can_write BOOLEAN)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT t.session_hash, a.actor_id, a.can_read, a.can_write
    FROM photobooks.photobook_collaboration_tickets t
    CROSS JOIN LATERAL app_internal.photobook_collaboration_access(t.session_hash, t.book_id, t.page_id)
        a
    WHERE t.token_hash = p_ticket_hash AND t.book_id = p_book_id AND t.page_id = p_page_id
        AND t.revoked_at IS NULL AND t.expires_at > statement_timestamp()
        AND a.can_read;
$$;

CREATE FUNCTION app_internal.resolve_photobook_ticket_generation(TEXT, UUID, UUID)
RETURNS TABLE(
    session_hash TEXT,
    actor_id UUID,
    can_read BOOLEAN,
    can_write BOOLEAN,
    generation BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
    SELECT a.session_hash, a.actor_id, a.can_read, a.can_write, p.collaboration_generation
    FROM app_internal.resolve_photobook_collaboration_ticket($1, $2, $3) a
    JOIN photobooks.photobook_collaboration_tickets t ON t.token_hash = $1
        AND t.book_id = $2 AND t.page_id = $3
    JOIN photobooks.pages p ON p.id = t.page_id AND p.book_id = t.book_id
    WHERE t.generation = p.collaboration_generation
$_$;
