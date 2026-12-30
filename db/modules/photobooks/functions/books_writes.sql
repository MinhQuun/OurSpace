-- Photobooks / Books Writes

CREATE FUNCTION app_internal.apply_photobook_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    recovery photobooks.photobook_trash_recoveries%ROWTYPE;
    book_resource_ids UUID[];
    next_version BIGINT;
    transition_command UUID;
    prior_purge_guard TEXT;
BEGIN
    IF OLD.source_module <> 'M01' OR OLD.source_type <> 'photobook'
        OR NEW.state = OLD.state THEN
        RETURN NEW;
    END IF;

    IF OLD.state = 'restored' AND NEW.state = 'purged' THEN
        DELETE FROM photobooks.photobook_trash_recoveries WHERE trash_item_id = OLD.id
            AND restored_at IS NOT NULL;
        RETURN NEW;
    END IF;

    IF OLD.state <> 'trashed' OR NEW.state NOT IN ('restored', 'purged') THEN
        RAISE EXCEPTION 'invalid photobook trash transition' USING ERRCODE = '23505';
    END IF;

    SELECT * INTO recovery FROM photobooks.photobook_trash_recoveries r
    WHERE r.trash_item_id = OLD.id AND r.book_id = OLD.source_id AND r.restored_at IS NULL
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook trash recovery unavailable' USING ERRCODE = '23505';
    END IF;

    PERFORM 1 FROM account_platform.resources r JOIN photobooks.photobooks b ON b.id = r.id
    WHERE r.id = OLD.source_id AND r.owner_id = OLD.owner_id AND r.module = 'M01'
        AND r.kind = 'photobook' AND r.deleted_at IS NOT NULL AND b.owner_id = OLD.owner_id
        AND b.status = 'trashed' FOR UPDATE OF r, b;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook trash source unavailable' USING ERRCODE = '23505';
    END IF;

    IF NEW.state = 'restored' THEN
        IF OLD.expires_at <= clock_timestamp() THEN
            RAISE EXCEPTION 'photobook trash restore expired' USING ERRCODE = '23505';
        END IF;
        UPDATE account_platform.resources SET deleted_at = NULL, version = version+1
        WHERE id = OLD.source_id AND owner_id = OLD.owner_id;
        UPDATE photobooks.photobooks SET status = recovery.prior_status, updated_at =
            clock_timestamp(), version = version+1
        WHERE id = OLD.source_id RETURNING version INTO next_version;
        UPDATE photobooks.photobook_trash_recoveries SET restored_at = clock_timestamp()
        WHERE trash_item_id = OLD.id;
        transition_command := gen_random_uuid();
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (OLD.owner_id, transition_command, 'M01', 'photobook.trash.restore',
            encode(sha256(convert_to(jsonb_build_array(OLD.id, 'restored')::TEXT, 'UTF8')), 'hex'),
            OLD.source_id);
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), OLD.owner_id, transition_command, 'M01',
            'photobook.trash.restore', OLD.source_id);
        INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
            source_revision, event_type)
        VALUES (gen_random_uuid(), OLD.owner_id, transition_command, 'M01', OLD.source_id,
            next_version, 'photobook.trash.restored');
        RETURN NEW;
    END IF;

    IF OLD.expires_at > clock_timestamp() THEN
        RAISE EXCEPTION 'photobook retention period has not elapsed'
            USING ERRCODE = '23505';
    END IF;
    SELECT COALESCE(array_agg(p.id), '{}'::UUID[]) || ARRAY[OLD.source_id]
    INTO book_resource_ids FROM photobooks.pages p WHERE p.book_id = OLD.source_id;
    IF EXISTS (SELECT 1 FROM app_internal.binary_objects o WHERE o.resource_id = ANY(
        book_resource_ids)) THEN
        RAISE EXCEPTION 'photobook purge awaits binary cleanup' USING ERRCODE = '23505';
    END IF;

    DELETE FROM app_internal.photobook_template_recoveries WHERE book_id = OLD.source_id;
    DELETE FROM photobooks.page_recoveries WHERE book_id = OLD.source_id;
    prior_purge_guard := current_setting('ourspace.photobook_retention_purge', TRUE);
    PERFORM set_config('ourspace.photobook_retention_purge', 'on', TRUE);
    DELETE FROM account_platform.resource_links WHERE source_id = ANY(book_resource_ids)
        OR target_id = ANY(book_resource_ids);
    DELETE FROM account_platform.resource_grants WHERE resource_id = ANY(book_resource_ids);
    DELETE FROM media_library.media_usage_links
    WHERE consumer_module = 'M01' AND consumer_resource_id = ANY(book_resource_ids);
    DELETE FROM photobooks.photobook_trash_recoveries WHERE book_id = OLD.source_id;
    UPDATE photobooks.photobooks SET published_publication_id = NULL
        WHERE id = OLD.source_id;
    DELETE FROM photobooks.pages WHERE book_id = OLD.source_id;
    DELETE FROM photobooks.photobook_publications WHERE book_id = OLD.source_id;
    PERFORM set_config('ourspace.photobook_retention_purge', COALESCE(prior_purge_guard, ''), TRUE);
    DELETE FROM photobooks.photobooks WHERE id = OLD.source_id;
    DELETE FROM account_platform.resources WHERE id = ANY(book_resource_ids);
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.duplicate_photobook(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_expected_version BIGINT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_session UUID;
    v_session_expiry TIMESTAMPTZ;
    v_source photobooks.photobooks%ROWTYPE;
    v_page photobooks.pages%ROWTYPE;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_book_id UUID;
    v_page_id UUID;
    v_element_id UUID;
    v_page_order BIGINT := 0;
    v_page_content JSONB;
    v_elements JSONB;
    v_item JSONB;
    v_media UUID;
    v_variant UUID;
    v_resource account_platform.resources%ROWTYPE;
    v_revision BIGINT;
BEGIN
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL OR p_command IS NULL OR p_book_id IS NULL
        OR p_expected_version IS NULL OR p_expected_version < 1 THEN
        RAISE EXCEPTION 'invalid photobook duplicate' USING ERRCODE = '22023';
    END IF;
    SELECT id, expires_at INTO v_session, v_session_expiry FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor AND revoked_at IS NULL
        AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook duplicate denied' USING ERRCODE = '42501';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::TEXT || ':' || p_command::TEXT, 0));
    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_expected_version)::TEXT,
        'UTF8')), 'hex');

    SELECT r.* INTO v_resource FROM account_platform.resources r
    JOIN photobooks.photobooks b ON b.id = r.id
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard' AND b.status <> 'trashed'
        AND app_internal.can_read_resource(p_session_hash, r.id)
        AND (r.owner_id = v_actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = r.id AND g.grantee_id = v_actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'))
    FOR UPDATE OF r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook duplicate denied' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M01' OR v_prior.action <> 'photobook.duplicate'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'photobook duplicate command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN v_prior.result_ref;
    END IF;

    SELECT b.* INTO v_source FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status IN ('draft', 'published', 'archived') FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook duplicate denied' USING ERRCODE = '42501';
    END IF;
    IF v_source.version <> p_expected_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;
    IF v_session_expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'photobook duplicate session expired' USING ERRCODE = '42501';
    END IF;

    v_book_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (v_book_id, 'M01', 'photobook', v_actor, 'standard');
    INSERT INTO photobooks.photobooks(id, owner_id, title, description, orientation, status)
    VALUES (v_book_id, v_actor, LEFT(v_source.title || ' — bản sao', 200), v_source.description,
        v_source.orientation, 'draft');

    FOR v_page IN
    SELECT p.* FROM photobooks.pages p
    JOIN account_platform.resources pr ON pr.id = p.id
    WHERE p.book_id = p_book_id AND pr.deleted_at IS NULL AND pr.access_mode = 'standard'
        AND app_internal.can_read_photobook_page(p_session_hash, p_book_id, p.id)
    ORDER BY p.page_order, p.id FOR SHARE OF p, pr
    LOOP
        v_page_order := v_page_order+1;
        v_elements := COALESCE(v_page.content->'elements', '[]'::JSONB);
        IF jsonb_typeof(v_elements) <> 'array' THEN
            RAISE EXCEPTION 'invalid photobook source content' USING ERRCODE = '22023';
        END IF;
        v_page_content := jsonb_set(v_page.content, '{elements}',
            COALESCE((SELECT jsonb_agg(
            CASE WHEN jsonb_typeof(item.value) = 'object'
            THEN jsonb_set(item.value, '{id}', to_jsonb(gen_random_uuid()::TEXT), TRUE)
            ELSE item.value END ORDER BY item.ordinality)
            FROM jsonb_array_elements(v_elements) WITH ORDINALITY item(value, ordinality)), '[]'::JSONB),
            TRUE);

        -- Lock and revalidate every referenced asset before any copy can commit.
        FOR v_item IN SELECT element FROM (
            SELECT element FROM jsonb_array_elements(v_elements) element
            WHERE element->>'type' = 'image'
            UNION ALL
            SELECT jsonb_build_object('type', 'background', 'mediaId', v_page.content#>>
            '{background,mediaId}')
            WHERE v_page.content#>>'{background,type}' = 'image'
        ) media_items(element)
        LOOP
            IF NOT COALESCE(pg_input_is_valid(v_item->>'mediaId', 'uuid'), FALSE) THEN
                RAISE EXCEPTION 'photobook source media denied' USING ERRCODE = '42501';
            END IF;
            v_media := (v_item->>'mediaId')::UUID;
            PERFORM 1 FROM account_platform.resources r
            JOIN media_library.media m ON m.id = r.id
            WHERE r.id = v_media AND r.module = 'M02' AND r.kind = 'media'
                AND r.deleted_at IS NULL AND r.access_mode = 'standard'
                AND app_internal.can_read_resource(p_session_hash, r.id) FOR SHARE OF r;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'photobook source media denied' USING ERRCODE = '42501';
            END IF;
            IF NULLIF(v_item->>'variantId', '') IS NOT NULL THEN
                IF NOT COALESCE(pg_input_is_valid(v_item->>'variantId', 'uuid'), FALSE) THEN
                    RAISE EXCEPTION 'photobook source media denied'
                        USING ERRCODE = '42501';
                END IF;
                v_variant := (v_item->>'variantId')::UUID;
                PERFORM 1 FROM media_library.media_variants variant
                WHERE variant.id = v_variant AND variant.media_id = v_media
                    AND variant.state = 'ready' FOR SHARE;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'photobook source media denied'
                        USING ERRCODE = '42501';
                END IF;
            ELSE
                v_variant := NULL;
            END IF;
        END LOOP;

        v_page_content := app_internal.rebind_photobook_slots(v_page.content, v_page_content);
        v_page_id := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
        VALUES (v_page_id, 'M01', 'page', v_actor, 'standard');
        INSERT INTO photobooks.pages(id, book_id, owner_id, page_order, title, content, access_mode)
        VALUES (v_page_id, v_book_id, v_actor, v_page_order, v_page.title, v_page_content,
            'inherited');

        FOR v_item IN SELECT element FROM (
            SELECT element FROM jsonb_array_elements(v_page_content->'elements') element
            WHERE element->>'type' = 'image'
            UNION ALL
            SELECT jsonb_build_object('type', 'background', 'mediaId', v_page_content#>>
            '{background,mediaId}')
            WHERE v_page_content#>>'{background,type}' = 'image'
        ) media_items(element)
        LOOP
            v_media := (v_item->>'mediaId')::UUID;
            v_variant := CASE WHEN COALESCE(pg_input_is_valid(v_item->>'variantId', 'uuid'), FALSE)
            THEN (v_item->>'variantId')::UUID ELSE NULL END;
            IF v_item->>'type' = 'background' THEN
                v_element_id := v_page_id;
            ELSE
                v_element_id := (v_item->>'id')::UUID;
            END IF;
            PERFORM app_internal.register_media_usage_link(p_session_hash, gen_random_uuid(),
                v_media,
                v_variant, 'M01', v_page_id, v_element_id, 'photobook_page', TRUE);
        END LOOP;
    END LOOP;

    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1
    WHERE id = v_book_id RETURNING version INTO v_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = v_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M01', 'photobook.duplicate', v_fingerprint, v_book_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M01', 'photobook.duplicate', v_book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M01', v_book_id, v_revision,
        'photobook.duplicated');
    RETURN v_book_id;
END;
$$;

CREATE FUNCTION app_internal.filter_hidden_photobook_layers()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    SELECT COALESCE(jsonb_agg(CASE WHEN jsonb_typeof(page.value->'content') = 'object'
        AND jsonb_typeof(page.value->'content'->'elements') = 'array'
        THEN jsonb_set(page.value, '{content,elements}',
        COALESCE((SELECT jsonb_agg(element.value ORDER BY element.ordinality)
        FROM jsonb_array_elements(page.value->'content'->'elements') WITH ORDINALITY AS element(
        value, ordinality)
        WHERE element.value->'hidden' IS DISTINCT FROM 'true'::JSONB), '[]'::JSONB), TRUE)
        ELSE page.value END ORDER BY page.ordinality), '[]'::JSONB)
    INTO NEW.pages
    FROM jsonb_array_elements(NEW.pages) WITH ORDINALITY AS page(value, ordinality);
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.guard_photobook_purge_contributions()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF OLD.source_module = 'M01' AND OLD.source_type = 'photobook'
        AND NEW.state = 'purged' THEN
        IF app_internal.photobook_has_partner_contribution(OLD.source_id, OLD.owner_id) THEN
            RAISE EXCEPTION 'photobook retains partner contributions'
                USING ERRCODE = '23505';
        END IF;
        IF EXISTS (
            SELECT 1 FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            WHERE g.resource_id = OLD.source_id AND g.revoked_at IS NULL
            AND s.state <> 'active'
        ) THEN
            RAISE EXCEPTION 'photobook retained in inactive space'
                USING ERRCODE = '23505';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.photobook_has_partner_contribution(
    p_book_id UUID,
    p_owner_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM photobooks.pages p
        WHERE p.book_id = p_book_id AND p.owner_id <> p_owner_id
    )
        OR EXISTS (
        SELECT 1 FROM photobooks.photobook_draft_revisions r
        WHERE r.book_id = p_book_id AND r.created_by <> p_owner_id
    )
        OR EXISTS (
        SELECT 1 FROM photobooks.photobook_publications pub
        WHERE pub.book_id = p_book_id AND pub.published_by <> p_owner_id
    )
        OR EXISTS (
        SELECT 1 FROM app_internal.audit_events ev
        WHERE ev.module = 'M01'
        AND ev.actor_id <> p_owner_id
        AND ev.resource_id IN (
        SELECT p_book_id
        UNION ALL
        SELECT p.id FROM photobooks.pages p WHERE p.book_id = p_book_id
    )
        AND ev.action NOT IN (
        'photobook.read', 'photobook.view', 'page.read', 'page.view',
        'photobook.pdf.export', 'photobook.export'
    )
    );
$$;

CREATE FUNCTION app_internal.photobook_presentation(
    p_session_hash TEXT,
    p_book UUID,
    p_source TEXT
)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH access AS (
        SELECT b.*, p.publication_version, p.published_at,
        (b.owner_id = actor.id OR (g.role = 'editor' AND b.status <> 'archived')) AS editable,
        g.role, g.grantee_id
        FROM photobooks.photobooks b
        CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS id) actor
        LEFT JOIN photobooks.photobook_publications p
        ON p.book_id = b.id AND p.id = b.published_publication_id
        LEFT JOIN LATERAL (
        SELECT grant_row.role, grant_row.grantee_id FROM account_platform.resource_grants grant_row
        JOIN account_platform.couple_spaces space ON space.id = grant_row.space_id
        AND space.state = 'active'
        WHERE grant_row.resource_id = b.id AND grant_row.revoked_at IS NULL
        AND grant_row.role IN ('viewer', 'commenter', 'editor')
        AND (actor.id = b.owner_id OR grant_row.grantee_id = actor.id)
        LIMIT 1
    ) g ON TRUE
        WHERE b.id = p_book AND b.status <> 'trashed'
        AND (b.owner_id = actor.id OR g.grantee_id = actor.id)
        AND app_internal.can_read_resource(p_session_hash, b.id)
    )
    SELECT jsonb_build_object(
        'theme', b.theme,
        'owner', COALESCE(owner_profile.display_name, 'Người dùng OurSpace'),
        'collaborator', CASE WHEN b.role IS NOT NULL THEN jsonb_build_object(
        'name', COALESCE(partner.display_name, 'Người đồng hành'), 'role', b.role) END,
        'publicationVersion', b.publication_version::TEXT,
        'coverMediaId', (
        SELECT u.media_id FROM media_library.media_usage_links u
        WHERE u.consumer_module = 'M01' AND u.consumer_resource_id = b.id
        AND u.placement_id = b.id
        AND u.usage_type = 'cover' AND u.revoked_at IS NULL
        AND EXISTS (SELECT FROM app_internal.read_media_preview_source(p_session_hash, u.media_id))
    ),
        'activity', CASE WHEN b.editable AND p_source <> 'published' THEN (
        SELECT COALESCE(jsonb_agg(jsonb_build_object('action', a.action, 'at', a.recorded_at)
        ORDER BY a.recorded_at DESC), '[]'::JSONB)
        FROM (SELECT action, recorded_at FROM app_internal.audit_events
        WHERE module = 'M01' AND resource_id = b.id
        AND action IN ('photobook.register', 'photobook.duplicate', 'photobook.publish',
        'photobook.orientation', 'photobook.orientation_restore')
        ORDER BY recorded_at DESC LIMIT 3) a
    ) ELSE jsonb_build_array(jsonb_build_object('action', 'photobook.publish', 'at', b.published_at))
        END
    )
    FROM access b
    LEFT JOIN account_platform.profiles owner_profile ON owner_profile.user_id = b.owner_id
    LEFT JOIN account_platform.profiles partner ON partner.user_id = b.grantee_id
    WHERE (p_source IN ('current', 'draft') AND b.editable)
        OR (p_source IN ('current', 'published') AND b.publication_version IS NOT NULL)
$$;

CREATE FUNCTION app_internal.register_photobook(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_description TEXT,
    p_orientation TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_id UUID;
    page_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_orientation IS NULL THEN
        RAISE EXCEPTION 'invalid photobook registration' USING ERRCODE = '22023';
    END IF;
    IF length(btrim(p_title)) < 1 OR p_orientation NOT IN ('portrait', 'landscape') THEN
        RAISE EXCEPTION 'invalid photobook fields' USING ERRCODE = '22023';
    END IF;

    -- Serialize a repeated command ID so concurrent retries create one Book/Page pair.
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_title, p_description, p_orientation)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.register'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    book_id := gen_random_uuid();
    page_id := gen_random_uuid();
    -- No grant is created: M10's resource registry therefore keeps this Book private.
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (book_id, 'M01', 'photobook', actor, 'standard');
    INSERT INTO photobooks.photobooks(id, owner_id, title, description, orientation)
    VALUES (book_id, actor, btrim(p_title), p_description, p_orientation);
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (page_id, 'M01', 'page', actor, 'standard');
    INSERT INTO photobooks.pages(id, book_id, owner_id, page_order, title)
    VALUES (page_id, book_id, actor, 1, 'Page 1');

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.register', fingerprint, book_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.register', book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', book_id, 1, 'photobook.registered');
    RETURN book_id;
END;
$$;

CREATE FUNCTION app_internal.register_photobook_presentation_base(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_description TEXT,
    p_orientation TEXT,
    p_theme TEXT,
    p_template_id TEXT,
    p_share_role TEXT,
    p_template_elements JSONB
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    book_id UUID;
    page_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    element_count INTEGER;
    share_space UUID;
    share_partner UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_orientation IS NULL
        OR p_theme IS NULL OR p_template_id IS NULL OR p_share_role IS NULL
        OR p_template_elements IS NULL
        OR jsonb_typeof(p_template_elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook registration' USING ERRCODE = '22023';
    END IF;
    IF length(btrim(p_title)) < 1 OR p_orientation NOT IN ('portrait', 'landscape')
        OR p_theme NOT IN ('classic', 'warm', 'minimal')
        OR p_template_id NOT IN (
        'blank-canvas', 'one-hero-photo', 'two-polaroids', 'memory-collage', 'diary-photo',
        'minimal-magazine', 'travel-memory', 'letter-to-you', 'four-photo-grid', 'celebration'
    ) OR p_share_role NOT IN ('private', 'viewer', 'commenter', 'editor')
        OR jsonb_array_length(p_template_elements) > 32
        OR (p_template_id IN (
        'one-hero-photo', 'two-polaroids', 'memory-collage', 'diary-photo', 'letter-to-you',
        'celebration'
    ) AND p_orientation <> 'portrait')
        OR (p_template_id IN ('minimal-magazine', 'travel-memory', 'four-photo-grid')
        AND p_orientation <> 'landscape')
        OR (p_template_id = 'blank-canvas' AND jsonb_array_length(p_template_elements) <> 0)
        OR (p_template_id <> 'blank-canvas' AND jsonb_array_length(p_template_elements) = 0) THEN
        RAISE EXCEPTION 'invalid photobook fields' USING ERRCODE = '22023';
    END IF;

    SELECT count(*)::INTEGER INTO element_count
    FROM jsonb_array_elements(p_template_elements) AS element(value)
    WHERE jsonb_typeof(value) = 'object'
        AND value->>'role' = 'canvas'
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
    IF element_count <> jsonb_array_length(p_template_elements) THEN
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
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_title, p_description, p_orientation, p_theme, p_template_id, p_share_role,
        p_template_elements
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.register.presentation'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    IF p_share_role <> 'private' THEN
        SELECT mine.space_id INTO share_space
        FROM account_platform.couple_memberships mine
        JOIN account_platform.couple_spaces space ON space.id = mine.space_id
            AND space.state = 'active'
        WHERE mine.account_id = actor AND mine.space_state = 'active';
        IF share_space IS NULL THEN
            RAISE EXCEPTION 'active partner required for photobook sharing'
                USING ERRCODE = '42501';
        END IF;
        PERFORM app_internal.lock_active_space_write(p_session_hash, share_space);
        SELECT partner.account_id INTO share_partner
        FROM account_platform.couple_memberships partner
        JOIN account_platform.accounts account ON account.id = partner.account_id
            AND account.state = 'active'
        WHERE partner.space_id = share_space AND partner.space_state = 'active'
            AND partner.account_id <> actor;
        IF share_partner IS NULL OR NOT EXISTS (
            SELECT 1 FROM app_internal.resource_role_policies policy
            WHERE policy.module = 'M01' AND policy.kind = 'photobook'
            AND policy.role = p_share_role
        ) THEN
            RAISE EXCEPTION 'active partner or supported photobook role required'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    book_id := gen_random_uuid();
    page_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (book_id, 'M01', 'photobook', actor, 'standard');
    INSERT INTO photobooks.photobooks(id, owner_id, title, description, orientation, theme)
    VALUES (book_id, actor, btrim(p_title), p_description, p_orientation, p_theme);
    IF p_share_role <> 'private' THEN
        INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id,
            space_id, role)
        VALUES (gen_random_uuid(), book_id, actor, share_partner, share_space, p_share_role);
    END IF;
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (page_id, 'M01', 'page', actor, 'standard');
    INSERT INTO photobooks.pages(id, book_id, owner_id, page_order, title, content)
    VALUES (page_id, book_id, actor, 1, 'Page 1', app_internal.with_photobook_template_slots(
        jsonb_build_object(
        'templateId', p_template_id,
        'elements', COALESCE((
        SELECT jsonb_agg(jsonb_set(value, '{id}', to_jsonb(gen_random_uuid()::TEXT), TRUE)
        ORDER BY ordinality)
        FROM jsonb_array_elements(p_template_elements) WITH ORDINALITY AS item(value, ordinality)
    ), '[]'::JSONB)
    )));

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.register.presentation', fingerprint, book_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.register', book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', book_id, 1, 'photobook.registered');
    RETURN book_id;
END;
$_$;

CREATE FUNCTION app_internal.register_photobook_with_presentation(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_description TEXT,
    p_orientation TEXT,
    p_theme TEXT,
    p_template_id TEXT,
    p_template_elements JSONB
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    book_id UUID;
    page_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    element_count INTEGER;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_orientation IS NULL
        OR p_theme IS NULL OR p_template_id IS NULL OR p_template_elements IS NULL
        OR jsonb_typeof(p_template_elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid photobook registration' USING ERRCODE = '22023';
    END IF;
    IF length(btrim(p_title)) < 1 OR p_orientation NOT IN ('portrait', 'landscape')
        OR p_theme NOT IN ('classic', 'warm', 'minimal')
        OR p_template_id NOT IN (
        'blank-canvas', 'one-hero-photo', 'two-polaroids', 'memory-collage', 'diary-photo',
        'minimal-magazine', 'travel-memory', 'letter-to-you', 'four-photo-grid', 'celebration'
    ) OR jsonb_array_length(p_template_elements) > 32
        OR (p_template_id IN (
        'one-hero-photo', 'two-polaroids', 'memory-collage', 'diary-photo', 'letter-to-you',
        'celebration'
    ) AND p_orientation <> 'portrait')
        OR (p_template_id IN ('minimal-magazine', 'travel-memory', 'four-photo-grid')
        AND p_orientation <> 'landscape')
        OR (p_template_id = 'blank-canvas' AND jsonb_array_length(p_template_elements) <> 0)
        OR (p_template_id <> 'blank-canvas' AND jsonb_array_length(p_template_elements) = 0) THEN
        RAISE EXCEPTION 'invalid photobook fields' USING ERRCODE = '22023';
    END IF;

    SELECT count(*)::INTEGER INTO element_count
    FROM jsonb_array_elements(p_template_elements) AS element(value)
    WHERE jsonb_typeof(value) = 'object'
        AND value->>'role' = 'canvas'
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
    IF element_count <> jsonb_array_length(p_template_elements) THEN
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
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_title, p_description, p_orientation, p_theme, p_template_id, p_template_elements
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.register.presentation'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    book_id := gen_random_uuid();
    page_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (book_id, 'M01', 'photobook', actor, 'standard');
    INSERT INTO photobooks.photobooks(id, owner_id, title, description, orientation, theme)
    VALUES (book_id, actor, btrim(p_title), p_description, p_orientation, p_theme);
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (page_id, 'M01', 'page', actor, 'standard');
    INSERT INTO photobooks.pages(id, book_id, owner_id, page_order, title, content)
    VALUES (page_id, book_id, actor, 1, 'Page 1', app_internal.with_photobook_template_slots(
        jsonb_build_object(
        'templateId', p_template_id,
        'elements', COALESCE((
        SELECT jsonb_agg(jsonb_set(value, '{id}', to_jsonb(gen_random_uuid()::TEXT), TRUE)
        ORDER BY ordinality)
        FROM jsonb_array_elements(p_template_elements) WITH ORDINALITY AS item(value, ordinality)
    ), '[]'::JSONB)
    )));

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.register.presentation', fingerprint, book_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.register', book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', book_id, 1, 'photobook.registered');
    RETURN book_id;
END;
$_$;

CREATE FUNCTION app_internal.register_photobook_with_presentation(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_description TEXT,
    p_orientation TEXT,
    p_theme TEXT,
    p_template_id TEXT,
    p_share_role TEXT,
    p_template_elements JSONB,
    p_cover UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    target UUID;
    replay BOOLEAN;
    media_owner UUID;
    audience UUID;
    source_space UUID;
BEGIN
    IF actor IS NULL OR p_command IS NULL THEN
        RAISE EXCEPTION 'invalid book session or command' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    SELECT EXISTS (SELECT FROM app_internal.command_receipts
        WHERE actor_id = actor AND command_id = p_command) INTO replay;

    target := app_internal.register_photobook_presentation_base(
        p_session_hash, p_command, p_title, p_description, p_orientation, p_theme, p_template_id,
        p_share_role, p_template_elements);
    IF replay THEN
        -- An exact retry never adds a new link or resurrects a revoked one.
        IF p_cover IS DISTINCT FROM (SELECT u.media_id FROM media_library.media_usage_links u
            WHERE u.consumer_module = 'M01' AND u.consumer_resource_id = target
            AND u.placement_id = target AND u.usage_type = 'cover') THEN
            RAISE EXCEPTION 'photobook command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN target;
    END IF;
    IF p_cover IS NULL THEN
        RETURN target;
    END IF;

    SELECT r.owner_id INTO media_owner FROM account_platform.resources r
    WHERE r.id = p_cover AND r.module = 'M02' AND r.kind = 'media'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND EXISTS (SELECT FROM app_internal.read_media_preview_source(p_session_hash, p_cover))
    FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'cover denied' USING ERRCODE = '42501';
    END IF;

    -- Creating a Book never implicitly grants access to its M02 source.
    FOR audience IN SELECT actor UNION SELECT g.grantee_id FROM account_platform.resource_grants g
    WHERE g.resource_id = target AND g.revoked_at IS NULL
    LOOP
        IF audience = media_owner THEN
            CONTINUE;
        END IF;
        SELECT g.space_id INTO source_space FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
        WHERE g.resource_id = p_cover AND g.grantee_id = audience AND g.revoked_at IS NULL
            AND g.role IN ('viewer', 'commenter', 'editor') FOR SHARE OF g, s;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'cover denied' USING ERRCODE = '42501';
        END IF;
        PERFORM app_internal.lock_active_space_write(p_session_hash, source_space);
    END LOOP;
    INSERT INTO media_library.media_usage_links(
        media_id, consumer_module, consumer_resource_id, placement_id, usage_type, created_by
    ) VALUES (p_cover, 'M01', target, target, 'cover', actor);
    RETURN target;
END;
$$;

CREATE FUNCTION app_internal.register_photobook_with_theme(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_description TEXT,
    p_orientation TEXT,
    p_theme TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_id UUID;
    page_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_orientation IS NULL
        OR p_theme IS NULL THEN
        RAISE EXCEPTION 'invalid photobook registration' USING ERRCODE = '22023';
    END IF;
    IF length(btrim(p_title)) < 1 OR p_orientation NOT IN ('portrait', 'landscape')
        OR p_theme NOT IN ('classic', 'warm', 'minimal') THEN
        RAISE EXCEPTION 'invalid photobook fields' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_title, p_description, p_orientation, p_theme
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.register.theme'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    book_id := gen_random_uuid();
    page_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (book_id, 'M01', 'photobook', actor, 'standard');
    INSERT INTO photobooks.photobooks(id, owner_id, title, description, orientation, theme)
    VALUES (book_id, actor, btrim(p_title), p_description, p_orientation, p_theme);
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (page_id, 'M01', 'page', actor, 'standard');
    INSERT INTO photobooks.pages(id, book_id, owner_id, page_order, title)
    VALUES (page_id, book_id, actor, 1, 'Page 1');

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.register.theme', fingerprint, book_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.register', book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', book_id, 1, 'photobook.registered');
    RETURN book_id;
END;
$$;

CREATE FUNCTION app_internal.trash_photobook(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_expected_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
BEGIN
    IF v_actor IS NOT NULL AND p_command IS NOT NULL AND p_book_id IS NOT NULL
        AND p_expected_version IS NOT NULL AND p_confirmed IS TRUE THEN
        v_fingerprint := encode(sha256(convert_to(
            jsonb_build_array(p_book_id, p_expected_version, p_confirmed)::TEXT, 'UTF8'
        )), 'hex');
        SELECT * INTO v_prior FROM app_internal.command_receipts
        WHERE actor_id = v_actor AND command_id = p_command;
        IF FOUND AND v_prior.module = 'M01' AND v_prior.action = 'photobook.trash'
            AND v_prior.request_hash = v_fingerprint THEN
            RETURN v_prior.result_ref;
        END IF;
    END IF;
    IF p_book_id IS NOT NULL THEN
        PERFORM app_internal.require_active_space_for_shared_resource(p_book_id, TRUE);
    END IF;
    RETURN app_internal.trash_photobook_0223(
        p_session_hash, p_command, p_book_id, p_expected_version, p_confirmed
    );
END;
$$;

CREATE FUNCTION app_internal.trash_photobook_0223(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_expected_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_book photobooks.photobooks%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    result_id UUID;
    next_version BIGINT;
    context_space UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_expected_version IS NULL
        OR p_expected_version < 1 OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook trash request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(
        jsonb_build_array(p_book_id, p_expected_version, p_confirmed)::TEXT, 'UTF8'
    )), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.trash'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook trash command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook trash denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook trash denied' USING ERRCODE = '42501';
    END IF;

    SELECT b.* INTO current_book
    FROM photobooks.photobooks b
    JOIN account_platform.resources r ON r.id = b.id
    WHERE b.id = p_book_id AND b.owner_id = actor AND r.owner_id = actor
        AND r.module = 'M01' AND r.kind = 'photobook' AND r.access_mode = 'standard'
        AND r.deleted_at IS NULL AND b.status IN ('draft', 'published', 'archived')
    FOR UPDATE OF b, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook trash denied' USING ERRCODE = '42501';
    END IF;
    IF current_book.version <> p_expected_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;

    SELECT g.space_id INTO context_space FROM account_platform.resource_grants g
    WHERE g.resource_id = p_book_id AND g.revoked_at IS NULL ORDER BY g.space_id LIMIT 1;
    UPDATE photobooks.photobooks SET status = 'trashed', updated_at = clock_timestamp(), version =
        version+1
    WHERE id = p_book_id RETURNING version INTO next_version;
    UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version+1
        WHERE id = p_book_id;
    INSERT INTO account_platform.trashed_items(owner_id, space_id, source_module, source_type,
        source_id, title_key)
    VALUES (actor, context_space, 'M01', 'photobook', p_book_id, current_book.title)
    RETURNING id INTO result_id;
    INSERT INTO photobooks.photobook_trash_recoveries(trash_item_id, book_id, prior_status)
    VALUES (result_id, p_book_id, current_book.status);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.trash', fingerprint, result_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.trash', p_book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, next_version, 'photobook.trashed');
    RETURN result_id;
END;
$$;

CREATE FUNCTION app_internal.register_photobook_with_presentation(
    TEXT,
    UUID,
    TEXT,
    TEXT,
    TEXT,
    TEXT,
    TEXT,
    TEXT,
    JSONB
)
RETURNS UUID
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
    SELECT app_internal.register_photobook_with_presentation($1, $2, $3, $4, $5, $6, $7, $8, $9,
        NULL::UUID)
$_$;
