-- Photobooks / Publishing

CREATE FUNCTION app_internal.can_read_published_photobook_page(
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
        CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
        WHERE p.id = p_page_id AND p.book_id = p_book_id AND caller.actor IS NOT NULL
        AND app_internal.can_read_resource(p_session_hash, p_book_id)
        AND (
        p.access_mode = 'inherited'
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        JOIN account_platform.accounts a ON a.id = g.grantee_id
        WHERE g.resource_id = p.id AND g.grantee_id = caller.actor
        AND g.revoked_at IS NULL AND s.state = 'active' AND a.state = 'active'
    )
    )
    );
$$;

CREATE FUNCTION app_internal.enforce_active_photobook_publication_space()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM account_platform.resources r
        WHERE r.id = NEW.book_id AND r.owner_id = NEW.published_by
    ) AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_memberships m ON m.space_id = g.space_id
        AND m.account_id = g.grantee_id
        JOIN account_platform.couple_spaces s ON s.id = m.space_id
        JOIN account_platform.accounts a ON a.id = m.account_id
        WHERE g.resource_id = NEW.book_id AND g.grantee_id = NEW.published_by
        AND g.role = 'editor' AND g.can_publish AND g.revoked_at IS NULL
        AND m.space_state = 'active' AND s.state = 'active' AND a.state = 'active'
    ) THEN
        RAISE EXCEPTION 'active Editor publish permission required'
            USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.enforce_active_photobook_publish_space()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.can_publish IS DISTINCT FROM OLD.can_publish
        AND EXISTS (
        SELECT 1 FROM account_platform.resources r
        WHERE r.id = NEW.resource_id AND r.module = 'M01' AND r.kind = 'photobook'
    )
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.couple_spaces s ON s.id = m.space_id
        JOIN account_platform.accounts a ON a.id = m.account_id
        WHERE m.space_id = NEW.space_id AND m.account_id = NEW.grantee_id
        AND m.space_state = 'active' AND s.state = 'active' AND a.state = 'active'
    ) THEN
        RAISE EXCEPTION 'active Couple Space required for publish grant changes'
            USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.list_owned_photobook_publications(
    p_session_hash TEXT,
    p_book_id UUID,
    p_before_version BIGINT DEFAULT NULL::BIGINT
)
RETURNS TABLE(
    id UUID,
    publication_version BIGINT,
    published_at TIMESTAMP WITH TIME ZONE,
    published_by UUID
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT p.id, p.publication_version, p.published_at, p.published_by
    FROM photobooks.photobook_publications p
    JOIN photobooks.photobooks b ON b.id = p.book_id
    JOIN account_platform.resources r ON r.id = b.id
    WHERE b.id = p_book_id AND r.owner_id = app_internal.session_actor(p_session_hash)
        AND r.module = 'M01' AND r.kind = 'photobook' AND r.deleted_at IS NULL
        AND b.status <> 'trashed' AND app_internal.can_read_resource(p_session_hash, r.id)
        AND (p_before_version IS NULL OR p.publication_version < p_before_version)
    ORDER BY p.publication_version DESC
    LIMIT 25
$$;

CREATE FUNCTION app_internal.publish_photobook(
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
    book_resource account_platform.resources%ROWTYPE;
    publication_id UUID;
    publication_version BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_expected_version IS NULL
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook publication request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_expected_version,
        p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.publish'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook publication command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook publication denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed')
        AND (book_resource.owner_id = actor OR EXISTS (SELECT 1 FROM account_platform.resource_grants
        g
        JOIN account_platform.couple_memberships m ON m.space_id = g.space_id
        AND m.account_id = g.grantee_id
        JOIN account_platform.accounts a ON a.id = m.account_id
        WHERE g.resource_id = b.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.can_publish AND g.revoked_at IS NULL AND a.state = 'active'))
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook publication denied' USING ERRCODE = '42501';
    END IF;
    IF current_book.version <> p_expected_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;

    SELECT COALESCE(max(p.publication_version), 0)+1 INTO publication_version
    FROM photobooks.photobook_publications p WHERE p.book_id = p_book_id;
    IF EXISTS (
        SELECT 1 FROM photobooks.pages page
        CROSS JOIN LATERAL (SELECT page.content->'background' AS background) choice
        LEFT JOIN media_library.media media ON media.id = CASE
        WHEN pg_input_is_valid(choice.background->>'mediaId', 'uuid') THEN (choice.background->>
        'mediaId')::UUID END
        LEFT JOIN account_platform.resources media_resource ON media_resource.id = media.id
        WHERE page.book_id = p_book_id AND choice.background->>'type' = 'image'
        AND (media.id IS NULL OR NOT app_internal.can_read_resource(p_session_hash, media.id))
    ) THEN
        RAISE EXCEPTION 'photobook publication background is no longer readable'
            USING ERRCODE = '42501';
    END IF;
    IF EXISTS (
        SELECT 1 FROM photobooks.pages page
        CROSS JOIN LATERAL (SELECT page.content->'background' AS background) choice
        JOIN media_library.media media ON media.id = CASE
        WHEN pg_input_is_valid(choice.background->>'mediaId', 'uuid') THEN (choice.background->>
        'mediaId')::UUID END
        JOIN account_platform.resources media_resource ON media_resource.id = media.id
        WHERE page.book_id = p_book_id AND choice.background->>'type' = 'image'
        AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants audience
        JOIN account_platform.couple_memberships audience_membership
        ON audience_membership.space_id = audience.space_id AND audience_membership.account_id =
        audience.grantee_id
        WHERE audience.resource_id = CASE WHEN page.access_mode = 'private' THEN page.id
        ELSE p_book_id END
        AND audience.role IN ('viewer', 'commenter', 'editor') AND audience.revoked_at IS NULL
        AND audience_membership.space_state = 'active'
        AND audience.grantee_id <> media_resource.owner_id
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants source_grant
        JOIN account_platform.couple_memberships source_membership
        ON source_membership.space_id = source_grant.space_id AND source_membership.account_id =
        source_grant.grantee_id
        WHERE source_grant.resource_id = media.id AND source_grant.grantee_id = audience.grantee_id
        AND source_grant.role IN ('viewer', 'commenter', 'editor')
        AND source_grant.revoked_at IS NULL
        AND source_membership.space_state = 'active'
    )
    )
    ) THEN
        RAISE EXCEPTION 'photobook publication background is not shared with current page readers'
            USING ERRCODE = '42501';
    END IF;
    publication_id := gen_random_uuid();
    INSERT INTO photobooks.photobook_publications(id, book_id, publication_version, title,
        description, orientation, pages, published_by)
    SELECT publication_id, b.id, publication_version, b.title, b.description, b.orientation,
        COALESCE((SELECT jsonb_agg(jsonb_build_object('id', pg.id, 'pageOrder', pg.page_order,
        'title', pg.title,
        'content', pg.content, 'version', pg.version) ORDER BY pg.page_order, pg.id)
        FROM photobooks.pages pg WHERE pg.book_id = b.id), '[]'::JSONB), actor
    FROM photobooks.photobooks b WHERE b.id = p_book_id;
    UPDATE photobooks.photobooks SET status = 'published', published_publication_id = publication_id,
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.publish', fingerprint, publication_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.publish', p_book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, current_book.version+1,
        'photobook.published');
    RETURN publication_id;
END;
$$;

CREATE FUNCTION app_internal.read_photobook_publish_grants(
    p_session_hash TEXT,
    p_book_id UUID
)
RETURNS TABLE(book_version BIGINT, grants JSONB)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT b.version,
        COALESCE(
        jsonb_agg(jsonb_build_object(
        'grantId', g.id,
        'granteeId', g.grantee_id,
        'granteeName', profile.display_name,
        'canPublish', g.can_publish
    ) ORDER BY profile.display_name NULLS LAST, g.id)
        FILTER (WHERE g.id IS NOT NULL),
        '[]'::JSONB
    )
    FROM account_platform.resources resource
    JOIN photobooks.photobooks b ON b.id = resource.id
    LEFT JOIN account_platform.resource_grants g ON g.resource_id = resource.id
        AND g.role = 'editor' AND g.revoked_at IS NULL
        AND EXISTS (
        SELECT 1 FROM account_platform.couple_spaces space
        JOIN account_platform.couple_memberships member ON member.space_id = space.id
        JOIN account_platform.accounts account ON account.id = member.account_id
        WHERE space.id = g.space_id AND space.state = 'active'
        AND member.account_id = g.grantee_id AND account.state = 'active'
    )
    LEFT JOIN account_platform.profiles profile ON profile.user_id = g.grantee_id
    WHERE resource.id = p_book_id AND resource.module = 'M01'
        AND resource.kind = 'photobook' AND resource.owner_id = app_internal.session_actor(
        p_session_hash)
        AND resource.deleted_at IS NULL AND resource.access_mode = 'standard'
        AND b.status NOT IN ('archived', 'trashed')
    GROUP BY b.version;
$$;

CREATE FUNCTION app_internal.reject_photobook_publication_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'DELETE'
        AND current_setting('ourspace.photobook_retention_purge', TRUE) = 'on'
        AND CURRENT_USER = pg_get_userbyid((SELECT c.relowner FROM pg_class c
        WHERE c.oid = TG_RELID)) THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'photobook publication is immutable' USING ERRCODE = '23514';
END;
$$;

CREATE FUNCTION app_internal.restore_photobook_publication(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_publication_id UUID,
    p_expected_book_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_book photobooks.photobooks%ROWTYPE;
    target photobooks.photobook_publications%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    result_revision UUID;
    base_revision BIGINT;
    order_offset BIGINT;
    page_record record;
    media_record record;
    page_count BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_publication_id IS NULL
        OR p_expected_book_version IS NULL OR p_expected_book_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook publication restore' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_book_id, p_publication_id, p_expected_book_version, p_confirmed
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.publication.restore'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook publication restore command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT b.* INTO current_book
    FROM photobooks.photobooks b JOIN account_platform.resources r ON r.id = b.id
    WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed')
        AND r.module = 'M01' AND r.kind = 'photobook' AND r.owner_id = actor
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE OF b, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook publication restore denied' USING ERRCODE = '42501';
    END IF;
    IF current_book.version <> p_expected_book_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;

    SELECT * INTO target FROM photobooks.photobook_publications
    WHERE id = p_publication_id AND book_id = p_book_id FOR SHARE;
    IF NOT FOUND OR jsonb_array_length(target.pages) = 0 THEN
        RAISE EXCEPTION 'photobook publication unavailable' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) item
        WHERE jsonb_typeof(item) <> 'object'
        OR NOT pg_input_is_valid(item->>'id', 'uuid')
        OR NOT pg_input_is_valid(item->>'pageOrder', 'bigint')
        OR (item->>'pageOrder')::BIGINT < 1
        OR jsonb_typeof(item->'content') <> 'object'
        OR jsonb_typeof(item->'title') <> 'string'
    ) OR (SELECT count(DISTINCT (item->>'id')::UUID) FROM jsonb_array_elements(target.pages) item)
    <> jsonb_array_length(target.pages)
        OR (SELECT count(DISTINCT (item->>'pageOrder')::BIGINT) FROM jsonb_array_elements(target.pages)
        item)
    <> jsonb_array_length(target.pages) THEN
        RAISE EXCEPTION 'invalid photobook publication snapshot' USING ERRCODE = '22023';
    END IF;

    FOR page_record IN
    SELECT DISTINCT parsed.id
    FROM (
        SELECT (item->>'id')::UUID AS id FROM jsonb_array_elements(target.pages) item
        UNION
        SELECT p.id FROM photobooks.pages p WHERE p.book_id = p_book_id
    ) parsed ORDER BY parsed.id
    LOOP
        PERFORM pg_advisory_xact_lock(hashtextextended(p_book_id::TEXT || ':' || page_record.id::TEXT,
            0));
    END LOOP;

    PERFORM 1 FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
    WHERE p.book_id = p_book_id ORDER BY p.id FOR UPDATE OF p, r;

    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) item
        LEFT JOIN photobooks.pages p ON p.id = (item->>'id')::UUID
        AND p.book_id = p_book_id
        LEFT JOIN account_platform.resources r ON r.id = p.id AND r.module = 'M01'
        AND r.kind = 'page'
        AND r.owner_id = current_book.owner_id
        WHERE p.id IS NULL OR r.id IS NULL
        OR (r.deleted_at IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM photobooks.page_recoveries recovery
        WHERE recovery.page_id = p.id AND recovery.book_id = p_book_id
        AND recovery.restored_at IS NULL
    ))
    ) THEN
        RAISE EXCEPTION 'photobook publication pages are no longer recoverable'
            USING ERRCODE = '40001';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_array_elements(target.pages) page
        CROSS JOIN LATERAL jsonb_array_elements(CASE
        WHEN jsonb_typeof(page#>'{content,elements}') = 'array' THEN page#>'{content,elements}'
        ELSE '[]'::JSONB END) element
        WHERE element->>'type' = 'image' AND (
        NOT pg_input_is_valid(element->>'id', 'uuid')
        OR
        NOT pg_input_is_valid(element->>'mediaId', 'uuid')
        OR NOT EXISTS (
        SELECT 1 FROM media_library.media media JOIN account_platform.resources resource ON resource.id
        = media.id
        WHERE media.id = CASE WHEN pg_input_is_valid(element->>'mediaId', 'uuid')
        THEN (element->>'mediaId')::UUID END
        AND resource.module = 'M02' AND resource.kind = 'media'
        AND resource.deleted_at IS NULL AND resource.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, media.id)
    )
        OR (element->>'variantId' IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM media_library.media_variants variant
        WHERE variant.id = CASE WHEN pg_input_is_valid(element->>'variantId', 'uuid')
        THEN (element->>'variantId')::UUID END
        AND variant.media_id = CASE WHEN pg_input_is_valid(element->>'mediaId', 'uuid')
        THEN (element->>'mediaId')::UUID END AND variant.state = 'ready'
    ))
    )
    ) THEN
        RAISE EXCEPTION 'photobook publication media is no longer readable'
            USING ERRCODE = '42501';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_array_elements(target.pages) page
        JOIN photobooks.pages p ON p.id = (page->>'id')::UUID AND p.book_id = p_book_id
        CROSS JOIN LATERAL jsonb_array_elements(CASE
        WHEN jsonb_typeof(page#>'{content,elements}') = 'array' THEN page#>'{content,elements}'
        ELSE '[]'::JSONB END) element
        JOIN media_library.media media ON media.id = CASE WHEN pg_input_is_valid(element->>'mediaId',
        'uuid')
        THEN (element->>'mediaId')::UUID END
        JOIN account_platform.resources media_resource ON media_resource.id = media.id
        WHERE element->>'type' = 'image'
        AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants audience
        JOIN account_platform.couple_spaces audience_space ON audience_space.id = audience.space_id
        WHERE audience.resource_id = CASE WHEN p.access_mode = 'private' THEN p.id
        ELSE p_book_id END
        AND audience.role IN ('viewer', 'commenter', 'editor')
        AND audience.revoked_at IS NULL AND audience_space.state = 'active'
        AND audience.grantee_id <> media_resource.owner_id
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants source_grant
        JOIN account_platform.couple_spaces source_space ON source_space.id = source_grant.space_id
        WHERE source_grant.resource_id = media.id AND source_grant.grantee_id = audience.grantee_id
        AND source_grant.role IN ('viewer', 'commenter', 'editor')
        AND source_grant.revoked_at IS NULL AND source_space.state = 'active'
    )
    )
    ) THEN
        RAISE EXCEPTION 'publication media is not shared with current page readers'
            USING ERRCODE = '42501';
    END IF;

    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) page
        JOIN photobooks.pages live_page ON live_page.id = CASE WHEN pg_input_is_valid(page->>'id',
        'uuid') THEN (page->>'id')::UUID END
        AND live_page.book_id = p_book_id
        CROSS JOIN LATERAL (SELECT page#>'{content,background}' AS background) choice
        LEFT JOIN media_library.media media ON media.id = CASE
        WHEN pg_input_is_valid(choice.background->>'mediaId', 'uuid') THEN (choice.background->>
        'mediaId')::UUID END
        WHERE choice.background->>'type' = 'image'
        AND (media.id IS NULL OR NOT app_internal.can_read_resource(p_session_hash, media.id))
    ) OR EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) page
        JOIN photobooks.pages live_page ON live_page.id = CASE WHEN pg_input_is_valid(page->>'id',
        'uuid') THEN (page->>'id')::UUID END
        AND live_page.book_id = p_book_id
        CROSS JOIN LATERAL (SELECT page#>'{content,background}' AS background) choice
        JOIN media_library.media media ON media.id = CASE
        WHEN pg_input_is_valid(choice.background->>'mediaId', 'uuid') THEN (choice.background->>
        'mediaId')::UUID END
        JOIN account_platform.resources media_resource ON media_resource.id = media.id
        WHERE choice.background->>'type' = 'image'
        AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants audience
        JOIN account_platform.couple_memberships audience_membership
        ON audience_membership.space_id = audience.space_id AND audience_membership.account_id =
        audience.grantee_id
        WHERE audience.resource_id = CASE WHEN COALESCE(page->>'accessMode', live_page.access_mode)
        = 'private' THEN live_page.id ELSE p_book_id END
        AND audience.role IN ('viewer', 'commenter', 'editor') AND audience.revoked_at IS NULL
        AND audience_membership.space_state = 'active' AND audience.grantee_id <> media_resource.owner_id
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants source_grant
        JOIN account_platform.couple_memberships source_membership
        ON source_membership.space_id = source_grant.space_id AND source_membership.account_id =
        source_grant.grantee_id
        WHERE source_grant.resource_id = media.id AND source_grant.grantee_id = audience.grantee_id
        AND source_grant.role IN ('viewer', 'commenter', 'editor')
        AND source_grant.revoked_at IS NULL
        AND source_membership.space_state = 'active'
    )
    )
    ) THEN
        RAISE EXCEPTION 'photobook restore background is not shared with current page readers'
            USING ERRCODE = '42501';
    END IF;
    SELECT count(*) INTO page_count FROM photobooks.pages WHERE book_id = p_book_id;
    SELECT COALESCE(max(page_order), 0)+page_count+1000 INTO order_offset
    FROM photobooks.pages WHERE book_id = p_book_id;

    INSERT INTO photobooks.photobook_draft_revisions(
        id, book_id, revision_number, reason, source_publication_id, snapshot, created_by
    )
    SELECT gen_random_uuid(), p_book_id, COALESCE(max(revision_number), 0)+1, 'before_restore',
        p_publication_id, jsonb_build_object(
        'title', current_book.title, 'description', current_book.description,
        'orientation', current_book.orientation, 'bookVersion', current_book.version,
        'pages', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', p.id, 'pageOrder', p.page_order, 'title', p.title, 'content', p.content,
        'version', p.version, 'accessMode', p.access_mode, 'deleted', r.deleted_at IS NOT NULL,
        'recoveryOrder', recovery.original_page_order
    ) ORDER BY p.page_order, p.id)
        FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
        LEFT JOIN photobooks.page_recoveries recovery ON recovery.page_id = p.id
        AND recovery.restored_at IS NULL
        WHERE p.book_id = p_book_id), '[]'::JSONB)
    ), actor
    FROM photobooks.photobook_draft_revisions WHERE book_id = p_book_id
    RETURNING revision_number INTO base_revision;

    INSERT INTO photobooks.photobook_draft_revisions(
        id, book_id, revision_number, reason, source_publication_id, snapshot, created_by
    ) VALUES (
        gen_random_uuid(), p_book_id, base_revision+1, 'restore', p_publication_id,
        jsonb_build_object('title', target.title, 'description', target.description,
        'orientation', target.orientation, 'pages', target.pages), actor
    ) RETURNING id INTO result_revision;

    FOR page_record IN
    SELECT p.id, p.page_order FROM photobooks.pages p
    JOIN account_platform.resources r ON r.id = p.id AND r.deleted_at IS NULL
    WHERE p.book_id = p_book_id AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) item WHERE (item->>'id')::UUID = p.id
    ) ORDER BY p.id
    LOOP
        UPDATE photobooks.page_recoveries SET original_page_order = page_record.page_order,
            deleted_by = actor, deleted_at = clock_timestamp(), restored_at = NULL, restored_by =
            NULL
        WHERE page_id = page_record.id AND restored_at IS NULL;
        IF NOT FOUND THEN
            INSERT INTO photobooks.page_recoveries(page_id, book_id, original_page_order, deleted_by)
            VALUES (page_record.id, p_book_id, page_record.page_order, actor);
        END IF;
    END LOOP;

    UPDATE photobooks.pages p SET page_order = order_offset+ordered.ordinal
    FROM (SELECT id, row_number() OVER (ORDER BY id) AS ordinal
        FROM photobooks.pages WHERE book_id = p_book_id) ordered
    WHERE p.id = ordered.id;

    UPDATE account_platform.resource_grants g SET revoked_at = clock_timestamp()
    WHERE g.resource_id IN (
        SELECT p.id FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
        AND r.deleted_at IS NULL
        WHERE p.book_id = p_book_id AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) item WHERE (item->>'id')::UUID = p.id
    )
    ) AND g.revoked_at IS NULL;
    UPDATE account_platform.resources r SET deleted_at = clock_timestamp(), version = version+1
    WHERE r.id IN (
        SELECT p.id FROM photobooks.pages p WHERE p.book_id = p_book_id
        AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) item WHERE (item->>'id')::UUID = p.id
    )
    ) AND r.deleted_at IS NULL;
    UPDATE media_library.media_usage_links usage SET revoked_at = clock_timestamp(), revoked_by =
        actor
    WHERE usage.consumer_module = 'M01' AND usage.consumer_resource_id IN (
        SELECT p.id FROM photobooks.pages p WHERE p.book_id = p_book_id
        AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) item WHERE (item->>'id')::UUID = p.id
    )
    ) AND usage.revoked_at IS NULL;

    UPDATE account_platform.resource_grants g SET revoked_at = clock_timestamp()
    WHERE g.resource_id IN (SELECT (item->>'id')::UUID FROM jsonb_array_elements(target.pages) item)
        AND g.revoked_at IS NULL
        AND EXISTS (SELECT 1 FROM account_platform.resources r WHERE r.id = g.resource_id
        AND r.deleted_at IS NOT NULL);
    UPDATE account_platform.resources r SET deleted_at = NULL, version = version+1
    WHERE r.id IN (SELECT (item->>'id')::UUID FROM jsonb_array_elements(target.pages) item)
        AND r.deleted_at IS NOT NULL;
    UPDATE photobooks.page_recoveries recovery SET restored_at = clock_timestamp(), restored_by =
        actor
    WHERE recovery.book_id = p_book_id AND recovery.restored_at IS NULL
        AND recovery.page_id IN (SELECT (item->>'id')::UUID FROM jsonb_array_elements(target.pages)
        item);

    UPDATE photobooks.pages p SET
    page_order = (item->>'pageOrder')::BIGINT,
        title = item->>'title', content = item->'content', updated_at = clock_timestamp(),
        version = p.version+1, collaboration_generation = p.collaboration_generation+1
    FROM jsonb_array_elements(target.pages) item
    WHERE p.id = (item->>'id')::UUID AND p.book_id = p_book_id;

    UPDATE media_library.media_usage_links usage SET revoked_at = clock_timestamp(), revoked_by =
        actor
    WHERE usage.consumer_module = 'M01' AND usage.usage_type = 'photobook_page'
        AND usage.consumer_resource_id IN (SELECT p.id FROM photobooks.pages p
        WHERE p.book_id = p_book_id)
        AND usage.revoked_at IS NULL AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) page
        CROSS JOIN LATERAL jsonb_array_elements(CASE
        WHEN jsonb_typeof(page#>'{content,elements}') = 'array' THEN page#>'{content,elements}'
        ELSE '[]'::JSONB END) element
        WHERE (page->>'id')::UUID = usage.consumer_resource_id
        AND element->>'type' = 'image' AND (element->>'id')::UUID = usage.placement_id
        AND (element->>'mediaId')::UUID = usage.media_id
        AND (element->>'variantId')::UUID IS NOT DISTINCT FROM usage.variant_id
    );

    FOR media_record IN
    SELECT (page->>'id')::UUID AS page_id,
        (element->>'id')::UUID AS element_id,
        (element->>'mediaId')::UUID AS media_id,
        CASE WHEN pg_input_is_valid(element->>'variantId', 'uuid')
    THEN (element->>'variantId')::UUID END AS variant_id
    FROM jsonb_array_elements(target.pages) page
    CROSS JOIN LATERAL jsonb_array_elements(CASE
        WHEN jsonb_typeof(page#>'{content,elements}') = 'array' THEN page#>'{content,elements}'
        ELSE '[]'::JSONB END) element
    WHERE element->>'type' = 'image'
        AND NOT EXISTS (
        SELECT 1 FROM media_library.media_usage_links usage
        WHERE usage.media_id = (element->>'mediaId')::UUID
        AND usage.variant_id IS NOT DISTINCT FROM CASE WHEN pg_input_is_valid(element->>'variantId',
        'uuid')
        THEN (element->>'variantId')::UUID END
        AND usage.consumer_module = 'M01' AND usage.consumer_resource_id = (page->>'id')::UUID
        AND usage.placement_id = (element->>'id')::UUID AND usage.usage_type = 'photobook_page'
        AND usage.revoked_at IS NULL
    )
    LOOP
        PERFORM app_internal.register_media_usage_link(
            p_session_hash,
            md5(p_command::TEXT || ':restore-media:' || media_record.page_id::TEXT || ':' ||
            media_record.element_id::TEXT)::UUID,
            media_record.media_id, media_record.variant_id, 'M01', media_record.page_id,
            media_record.element_id, 'photobook_page', TRUE
        );
    END LOOP;

    FOR media_record IN
    SELECT (page->>'id')::UUID AS page_id,
        (page#>>'{content,background,mediaId}')::UUID AS media_id
    FROM jsonb_array_elements(target.pages) page
    WHERE page#>>'{content,background,type}' = 'image'
        AND pg_input_is_valid(page#>>'{content,background,mediaId}', 'uuid')
        AND NOT EXISTS (
        SELECT 1 FROM media_library.media_usage_links usage
        WHERE usage.media_id = (page#>>'{content,background,mediaId}')::UUID
        AND usage.variant_id IS NULL AND usage.consumer_module = 'M01'
        AND usage.consumer_resource_id = (page->>'id')::UUID
        AND usage.placement_id = (page->>'id')::UUID
        AND usage.usage_type = 'photobook_page' AND usage.revoked_at IS NULL
    )
    LOOP
        PERFORM app_internal.register_media_usage_link(
            p_session_hash,
            md5(p_command::TEXT || ':restore-background:' || media_record.page_id::TEXT)::UUID,
            media_record.media_id, NULL, 'M01', media_record.page_id, media_record.page_id,
            'photobook_page', TRUE
        );
    END LOOP;

    UPDATE photobooks.photobooks SET title = target.title, description = target.description,
        orientation = target.orientation, status = 'draft', updated_at = clock_timestamp(), version
        = version+1
    WHERE id = p_book_id;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.publication.restore', fingerprint, result_revision);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.publication.restore', p_book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, current_book.version+1,
        'photobook.publication.restored');
    PERFORM pg_catalog.pg_notify('photobook_page_list_changed', p_book_id::TEXT);
    RETURN result_revision;
END;
$$;

CREATE FUNCTION app_internal.set_photobook_archive(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_expected_version BIGINT,
    p_action TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_prior app_internal.command_receipts%ROWTYPE;
    v_action TEXT;
    v_fingerprint TEXT;
BEGIN
    IF v_actor IS NOT NULL AND p_command IS NOT NULL AND p_book_id IS NOT NULL
        AND p_expected_version IS NOT NULL AND p_action IN ('archive', 'restore')
        AND p_confirmed IS TRUE THEN
        v_action := 'photobook.' || CASE WHEN p_action = 'archive' THEN 'archive'
            ELSE 'archive.restore' END;
        v_fingerprint := encode(sha256(convert_to(
            jsonb_build_array(p_book_id, p_expected_version, p_action, p_confirmed)::TEXT, 'UTF8'
        )), 'hex');
        SELECT * INTO v_prior FROM app_internal.command_receipts
        WHERE actor_id = v_actor AND command_id = p_command;
        IF FOUND AND v_prior.module = 'M01' AND v_prior.action = v_action
            AND v_prior.request_hash = v_fingerprint THEN
            RETURN v_prior.result_ref;
        END IF;
    END IF;
    IF p_book_id IS NOT NULL THEN
        PERFORM app_internal.require_active_space_for_shared_resource(p_book_id, TRUE);
    END IF;
    RETURN app_internal.set_photobook_archive_0223(
        p_session_hash, p_command, p_book_id, p_expected_version, p_action, p_confirmed
    );
END;
$$;

CREATE FUNCTION app_internal.set_photobook_archive_0223(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_expected_version BIGINT,
    p_action TEXT,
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
    next_status TEXT;
    next_version BIGINT;
    receipt_action TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_expected_version IS NULL
        OR p_expected_version < 1 OR p_action NOT IN ('archive', 'restore')
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid photobook archive request' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    receipt_action := 'photobook.' || CASE WHEN p_action = 'archive' THEN 'archive'
        ELSE 'archive.restore' END;
    fingerprint := encode(sha256(convert_to(
        jsonb_build_array(p_book_id, p_expected_version, p_action, p_confirmed)::TEXT, 'UTF8'
    )), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> receipt_action
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook archive command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook archive denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook archive denied' USING ERRCODE = '42501';
    END IF;

    SELECT b.* INTO current_book
    FROM photobooks.photobooks b
    JOIN account_platform.resources r ON r.id = b.id
    WHERE b.id = p_book_id AND b.owner_id = actor AND r.owner_id = actor
        AND r.module = 'M01' AND r.kind = 'photobook' AND r.access_mode = 'standard'
        AND r.deleted_at IS NULL
    FOR UPDATE OF b, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook archive denied' USING ERRCODE = '42501';
    END IF;
    IF current_book.version <> p_expected_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;

    IF p_action = 'archive' THEN
        IF current_book.status NOT IN ('draft', 'published') THEN
            RAISE EXCEPTION 'photobook cannot be archived' USING ERRCODE = '23505';
        END IF;
        next_status := 'archived';
    ELSE
        IF current_book.status <> 'archived' THEN
            RAISE EXCEPTION 'photobook is not archived' USING ERRCODE = '23505';
        END IF;
        next_status := CASE WHEN current_book.published_publication_id IS NULL THEN 'draft'
            ELSE 'published' END;
    END IF;

    UPDATE photobooks.photobooks SET status = next_status, updated_at = clock_timestamp(), version =
        version+1
    WHERE id = p_book_id RETURNING version INTO next_version;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', receipt_action, fingerprint, p_book_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', receipt_action, p_book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, next_version,
        CASE WHEN p_action = 'archive' THEN 'photobook.archived' ELSE 'photobook.archive.restored'
        END);
    RETURN p_book_id;
END;
$$;

CREATE FUNCTION app_internal.set_photobook_publish_grant(
    p_session_hash TEXT,
    p_command UUID,
    p_book_id UUID,
    p_grantee_id UUID,
    p_can_publish BOOLEAN,
    p_expected_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    book_resource account_platform.resources%ROWTYPE;
    current_book photobooks.photobooks%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_grantee_id IS NULL
        OR p_can_publish IS NULL OR p_expected_version IS NULL OR p_expected_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'explicit photobook publish permission required'
            USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id, p_grantee_id, p_can_publish,
        p_expected_version, p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'photobook.publish_grant'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'photobook permission command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN TRUE;
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.owner_id = actor AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'photobook permission denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id = p_book_id FOR UPDATE;
    IF NOT FOUND OR current_book.status IN ('archived', 'trashed') THEN
        RAISE EXCEPTION 'photobook permission denied' USING ERRCODE = '42501';
    END IF;
    IF current_book.version <> p_expected_version THEN
        RAISE EXCEPTION 'stale photobook version' USING ERRCODE = '40001';
    END IF;

    UPDATE account_platform.resource_grants g SET can_publish = p_can_publish
    WHERE g.resource_id = p_book_id AND g.grantee_id = p_grantee_id
        AND g.role = 'editor'
        AND g.revoked_at IS NULL
        AND EXISTS (SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.accounts a ON a.id = m.account_id
        WHERE m.space_id = g.space_id AND m.account_id = p_grantee_id
        AND a.state = 'active');
    IF NOT FOUND THEN
        RAISE EXCEPTION 'active editor grant required' USING ERRCODE = '42501';
    END IF;

    UPDATE photobooks.photobooks SET version = version+1, updated_at = clock_timestamp()
    WHERE id = p_book_id RETURNING version INTO revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.publish_grant', fingerprint, p_book_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', CASE WHEN p_can_publish THEN
        'photobook.publish_grant' ELSE 'photobook.publish_revoke' END, p_book_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, revision, CASE
        WHEN p_can_publish THEN 'photobook.publish_granted' ELSE 'photobook.publish_revoked' END);
    RETURN TRUE;
END;
$$;

CREATE FUNCTION app_internal.read_owned_photobook_publication(
    p_session_hash TEXT,
    p_book_id UUID,
    p_publication_id UUID
)
RETURNS TABLE(
    id UUID,
    publication_version BIGINT,
    title TEXT,
    description TEXT,
    orientation TEXT,
    pages JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT publication.id, publication.publication_version, publication.title,
        publication.description, publication.orientation,
        COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'id', page.id, 'title', snapshot.value->'title', 'pageOrder', snapshot.value->'pageOrder',
        'version', snapshot.value->'version',
        'content', jsonb_build_object('background', CASE
        WHEN (snapshot.value#>'{content,background}')->>'type' = 'image'
        AND NOT EXISTS (
        SELECT 1 FROM media_library.media media
        WHERE media.id = CASE WHEN pg_input_is_valid((snapshot.value#>'{content,background}')->>
        'mediaId', 'uuid')
        THEN ((snapshot.value#>'{content,background}')->>'mediaId')::UUID END
        AND app_internal.can_read_resource(p_session_hash, media.id)
    ) THEN NULL
        ELSE snapshot.value#>'{content,background}' END,
        'elements', visible.elements)
    ) ORDER BY snapshot.ordinal)
        FROM jsonb_array_elements(publication.pages) WITH ORDINALITY AS snapshot(value, ordinal)
        JOIN photobooks.pages page ON page.book_id = publication.book_id
        AND page.id = (snapshot.value->>'id')::UUID
        CROSS JOIN LATERAL (
        SELECT COALESCE(jsonb_agg(element.value ORDER BY element.ordinal), '[]'::JSONB) AS elements
        FROM jsonb_array_elements(CASE WHEN jsonb_typeof(snapshot.value#>'{content,elements}') =
        'array'
        THEN snapshot.value#>'{content,elements}' ELSE '[]'::JSONB END)
        WITH ORDINALITY AS element(value, ordinal)
        WHERE element.value->'hidden' IS DISTINCT FROM 'true'::JSONB
        AND (element.value->>'type' IN ('text', 'shape', 'sticker')
        OR (element.value->>'type' = 'image' AND EXISTS (
        SELECT 1 FROM media_library.media media
        WHERE media.id = CASE WHEN pg_input_is_valid(element.value->>'mediaId', 'uuid')
        THEN (element.value->>'mediaId')::UUID END
        AND app_internal.can_read_resource(p_session_hash, media.id)
        AND (element.value->>'variantId' IS NULL OR EXISTS (
        SELECT 1 FROM media_library.media_variants variant
        WHERE variant.id = CASE WHEN pg_input_is_valid(element.value->>'variantId', 'uuid')
        THEN (element.value->>'variantId')::UUID END
        AND variant.media_id = media.id AND variant.state = 'ready'
    ))
    )))
    ) visible
        WHERE app_internal.can_read_photobook_page(p_session_hash, p_book_id, page.id)
        OR app_internal.can_read_published_photobook_page(p_session_hash, p_book_id, page.id)
    ), '[]'::JSONB)
    FROM photobooks.photobook_publications publication
    JOIN photobooks.photobooks book ON book.id = publication.book_id
    JOIN account_platform.resources resource ON resource.id = book.id
    WHERE publication.id = p_publication_id AND book.id = p_book_id
        AND resource.owner_id = app_internal.session_actor(p_session_hash)
        AND resource.module = 'M01' AND resource.kind = 'photobook'
        AND resource.deleted_at IS NULL
        AND book.status <> 'trashed' AND app_internal.can_read_resource(p_session_hash, book.id)
$$;
