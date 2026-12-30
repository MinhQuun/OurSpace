-- Photobooks / Books Reads

CREATE FUNCTION app_internal.list_photobook_library(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    title TEXT,
    description TEXT,
    orientation TEXT,
    status TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT,
    opening_page_id UUID,
    can_manage_lifecycle BOOLEAN,
    can_duplicate BOOLEAN,
    owner_display_name TEXT,
    readable_page_count INTEGER
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT b.id,
        CASE WHEN owner_or_editor.allowed THEN b.title ELSE publication.title END,
        CASE WHEN owner_or_editor.allowed THEN b.description ELSE publication.description END,
        CASE WHEN owner_or_editor.allowed THEN b.orientation ELSE publication.orientation END,
        CASE WHEN owner_or_editor.allowed THEN b.status ELSE 'published' END,
        CASE WHEN owner_or_editor.allowed THEN b.created_at ELSE publication.published_at END,
        CASE WHEN owner_or_editor.allowed THEN b.updated_at ELSE publication.published_at END,
        CASE WHEN owner_or_editor.allowed THEN b.version ELSE publication.publication_version END,
        (SELECT (item.page->>'id')::UUID
        FROM jsonb_array_elements(CASE WHEN owner_or_editor.allowed THEN
        COALESCE((SELECT jsonb_agg(jsonb_build_object('id', p.id, 'pageOrder', p.page_order)
        ORDER BY p.page_order, p.id) FROM photobooks.pages p WHERE p.book_id = b.id
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id)), '[]'::JSONB)
        ELSE publication.pages END) WITH ORDINALITY AS item(page, ordinal)
        WHERE EXISTS (SELECT 1 FROM photobooks.pages p WHERE p.id = (item.page->>'id')::UUID
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id))
        ORDER BY item.ordinal LIMIT 1),
        r.owner_id = caller.actor AND b.status IN ('draft', 'published', 'archived'),
        COALESCE(owner_or_editor.allowed, FALSE) AND b.status IN ('draft', 'published', 'archived'),
        COALESCE(owner_profile.display_name, 'Người dùng OurSpace'),
        CASE WHEN owner_or_editor.allowed THEN
    (SELECT count(*)::INTEGER FROM photobooks.pages p WHERE p.book_id = b.id
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id))
    ELSE (SELECT count(*)::INTEGER FROM jsonb_array_elements(publication.pages) item(page)
        WHERE EXISTS (SELECT 1 FROM photobooks.pages p WHERE p.id = (item.page->>'id')::UUID
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id))) END
    FROM photobooks.photobooks b JOIN account_platform.resources r ON r.id = b.id
    LEFT JOIN account_platform.profiles owner_profile ON owner_profile.user_id = r.owner_id
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
    LEFT JOIN LATERAL (
        SELECT TRUE AS allowed WHERE r.owner_id = caller.actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = b.id AND g.grantee_id = caller.actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active')
    ) owner_or_editor ON TRUE
    LEFT JOIN photobooks.photobook_publications publication
    ON publication.id = b.published_publication_id AND publication.book_id = b.id
    WHERE caller.actor IS NOT NULL AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(p_session_hash, b.id)
        AND ((owner_or_editor.allowed AND b.status NOT IN ('archived', 'trashed'))
        OR
        (r.owner_id = caller.actor AND b.status = 'archived') OR
        (b.status <> 'trashed' AND publication.id IS NOT NULL AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = b.id AND g.grantee_id = caller.actor
        AND g.role IN ('viewer', 'commenter') AND g.revoked_at IS NULL
        AND s.state = 'active')))
    ORDER BY b.updated_at DESC, b.id DESC;
$$;

CREATE FUNCTION app_internal.list_photobooks(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    title TEXT,
    description TEXT,
    orientation TEXT,
    status TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT,
    opening_page_id UUID
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT b.id,
        CASE WHEN owner_or_editor.allowed THEN b.title ELSE publication.title END,
        CASE WHEN owner_or_editor.allowed THEN b.description ELSE publication.description END,
        CASE WHEN owner_or_editor.allowed THEN b.orientation ELSE publication.orientation END,
        CASE WHEN owner_or_editor.allowed THEN b.status ELSE 'published' END,
        CASE WHEN owner_or_editor.allowed THEN b.created_at ELSE publication.published_at END,
        CASE WHEN owner_or_editor.allowed THEN b.updated_at ELSE publication.published_at END,
        CASE WHEN owner_or_editor.allowed THEN b.version ELSE publication.publication_version END,
        (SELECT (item.page->>'id')::UUID
        FROM jsonb_array_elements(CASE WHEN owner_or_editor.allowed THEN
        COALESCE((SELECT jsonb_agg(jsonb_build_object('id', p.id, 'pageOrder', p.page_order)
        ORDER BY p.page_order, p.id) FROM photobooks.pages p WHERE p.book_id = b.id
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id)), '[]'::JSONB)
        ELSE publication.pages END) WITH ORDINALITY AS item(page, ordinal)
        WHERE EXISTS (SELECT 1 FROM photobooks.pages p WHERE p.id = (item.page->>'id')::UUID
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id))
        ORDER BY item.ordinal LIMIT 1)
    FROM photobooks.photobooks b JOIN account_platform.resources r ON r.id = b.id
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
    LEFT JOIN LATERAL (
        SELECT TRUE AS allowed WHERE r.owner_id = caller.actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g WHERE g.resource_id = b.id
        AND g.grantee_id = caller.actor
        AND g.role = 'editor' AND g.revoked_at IS NULL)
    ) owner_or_editor ON TRUE
    LEFT JOIN photobooks.photobook_publications publication
    ON publication.id = b.published_publication_id AND publication.book_id = b.id
    WHERE caller.actor IS NOT NULL AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(p_session_hash, b.id)
        AND ((owner_or_editor.allowed AND b.status NOT IN ('archived', 'trashed'))
        OR
        (b.status <> 'trashed' AND publication.id IS NOT NULL AND EXISTS (SELECT 1
        FROM account_platform.resource_grants g
        WHERE g.resource_id = b.id AND g.grantee_id = caller.actor
        AND g.role IN ('viewer', 'commenter') AND g.revoked_at IS NULL)))
    ORDER BY b.updated_at DESC, b.id DESC;
$$;

CREATE FUNCTION app_internal.read_photobook(p_session_hash TEXT, p_book_id UUID)
RETURNS TABLE(
    id UUID,
    title TEXT,
    description TEXT,
    orientation TEXT,
    status TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT,
    pages JSONB,
    can_edit BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT b.id,
        CASE WHEN owner_or_editor.allowed THEN b.title ELSE publication.title END,
        CASE WHEN owner_or_editor.allowed THEN b.description ELSE publication.description END,
        CASE WHEN owner_or_editor.allowed THEN b.orientation ELSE publication.orientation END,
        CASE WHEN owner_or_editor.allowed THEN b.status ELSE 'published' END,
        CASE WHEN owner_or_editor.allowed THEN b.created_at ELSE publication.published_at END,
        CASE WHEN owner_or_editor.allowed THEN b.updated_at ELSE publication.published_at END,
        CASE WHEN owner_or_editor.allowed THEN b.version ELSE publication.publication_version END,
        CASE WHEN owner_or_editor.allowed THEN COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'id', p.id, 'pageOrder', p.page_order, 'title', p.title, 'content', p.content, 'version', p.version,
        'accessMode', p.access_mode,
        'canManage', r.owner_id = caller.actor OR p.access_mode = 'inherited'
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p.id AND g.grantee_id = caller.actor
        AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    )
    ) ORDER BY p.page_order, p.id)
        FROM photobooks.pages p JOIN account_platform.resources r ON r.id = p.id
        WHERE p.book_id = b.id AND r.deleted_at IS NULL
        AND app_internal.can_read_photobook_page(p_session_hash, b.id, p.id)
    ), '[]'::JSONB) ELSE COALESCE((
        SELECT jsonb_agg(item.page ORDER BY item.ordinal)
        FROM jsonb_array_elements(publication.pages) WITH ORDINALITY AS item(page, ordinal)
        JOIN photobooks.pages p ON p.id = (item.page->>'id')::UUID
        WHERE p.book_id = b.id AND app_internal.can_read_published_photobook_page(p_session_hash, b.id,
        p.id)
    ), '[]'::JSONB) END,
        COALESCE(owner_or_editor.allowed, FALSE)
    FROM photobooks.photobooks b
    JOIN account_platform.resources r ON r.id = b.id
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
    LEFT JOIN LATERAL (
        SELECT TRUE AS allowed WHERE r.owner_id = caller.actor OR EXISTS (
        SELECT FROM app_internal.media_effective_grants(caller.actor, b.id) g
        WHERE g.access_role = 'editor'
    )
    ) owner_or_editor ON TRUE
    LEFT JOIN photobooks.photobook_publications publication
    ON publication.id = b.published_publication_id AND publication.book_id = b.id
    WHERE b.id = p_book_id AND caller.actor IS NOT NULL AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(p_session_hash, b.id)
        AND ((owner_or_editor.allowed AND b.status NOT IN ('archived', 'trashed'))
        OR
        (publication.id IS NOT NULL AND b.status <> 'trashed' AND EXISTS (
        SELECT FROM app_internal.media_effective_grants(caller.actor, b.id) g
        WHERE g.access_role IN ('viewer', 'commenter')
    )));
$$;

CREATE FUNCTION app_internal.read_photobook_permission_history(
    p_session_hash TEXT,
    p_book_id UUID,
    p_limit INTEGER,
    p_offset INTEGER
)
RETURNS TABLE(total_count BIGINT, entries JSONB)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_book_id IS NULL OR p_limit IS NULL OR p_offset IS NULL
        OR p_limit < 1 OR p_limit > 100 OR p_offset < 0 THEN
        RAISE EXCEPTION 'invalid photobook permission history request'
            USING ERRCODE = '22023';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM account_platform.resources r
        WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.owner_id = actor AND r.deleted_at IS NULL
    ) THEN
        RAISE EXCEPTION 'photobook permission history denied' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    WITH history AS (
        SELECT a.event_id,
        a.action,
        a.actor_id,
        a.recorded_at,
        CASE WHEN a.action = 'photobook.page.access' THEN p.book_id
        ELSE p_book_id END AS book_id,
        CASE WHEN a.action = 'photobook.page.access' THEN a.resource_id
        ELSE NULL::UUID END AS page_id,
        CASE WHEN a.action IN ('permission.grant', 'permission.revoke')
        THEN g.grantee_id ELSE NULL::UUID END AS grantee_id,
        CASE WHEN a.action IN ('permission.grant', 'permission.revoke')
        THEN profile.display_name ELSE NULL::TEXT END AS grantee_name,
        CASE WHEN a.action IN ('permission.grant', 'permission.revoke')
        THEN g.role ELSE NULL::TEXT END AS grantee_role,
        CASE WHEN a.action = 'photobook.page.access' THEN p.page_order
        ELSE NULL::INTEGER END AS page_order
        FROM app_internal.audit_events a
        LEFT JOIN app_internal.command_receipts receipt
        ON receipt.actor_id = a.actor_id AND receipt.command_id = a.command_id
        LEFT JOIN account_platform.resource_grants g ON g.id = receipt.result_ref
        LEFT JOIN account_platform.profiles profile ON profile.user_id = g.grantee_id
        LEFT JOIN photobooks.pages p ON p.id = a.resource_id
        AND a.module = 'M01' AND a.action = 'photobook.page.access'
        WHERE
        (a.module = 'M01' AND a.action IN (
        'photobook.publish_grant', 'photobook.publish_revoke', 'photobook.page.access'
    ) AND (
        a.resource_id = p_book_id OR p.book_id = p_book_id
    ))
        OR (a.module = 'M10' AND a.action IN ('permission.grant', 'permission.revoke')
        AND a.resource_id = p_book_id)

        UNION ALL

        -- PB-02 creates the first grant inside the registration command (0277).
        -- Use the real registration event and the grant as it was issued, even
        -- after revocation. A later grant is a separate M10 command.
        SELECT registration.event_id, 'permission.grant'::TEXT, initial.granted_by,
        initial.granted_at, p_book_id, NULL::UUID, initial.grantee_id,
        partner.display_name, initial.role, NULL::INTEGER
        FROM app_internal.audit_events registration
        JOIN app_internal.command_receipts creation
        ON creation.actor_id = registration.actor_id AND creation.command_id = registration.command_id
        AND creation.module = 'M01' AND creation.action = 'photobook.register.presentation'
        AND creation.result_ref = p_book_id
        JOIN photobooks.photobooks book ON book.id = p_book_id AND book.owner_id = actor
        JOIN account_platform.resource_grants initial
        ON initial.resource_id = book.id AND initial.granted_by = actor
        AND initial.granted_at BETWEEN book.created_at AND registration.recorded_at
        LEFT JOIN account_platform.profiles partner ON partner.user_id = initial.grantee_id
        WHERE registration.module = 'M01' AND registration.action = 'photobook.register'
        AND registration.resource_id = p_book_id AND registration.actor_id = actor
        AND NOT EXISTS (
        SELECT FROM app_internal.audit_events issuance
        JOIN app_internal.command_receipts issued
        ON issued.actor_id = issuance.actor_id AND issued.command_id = issuance.command_id
        WHERE issuance.module = 'M10' AND issuance.action = 'permission.grant'
        AND issuance.resource_id = p_book_id AND issued.result_ref = initial.id
    )
    ),
        page_data AS (
        SELECT * FROM history
        ORDER BY recorded_at DESC, event_id DESC
        LIMIT p_limit OFFSET p_offset
    )
    SELECT (SELECT count(*) FROM history)::BIGINT,
        COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'eventId', event_id,
        'action', action,
        'actorId', actor_id,
        'bookId', book_id,
        'pageId', page_id,
        'pageOrder', page_order,
        'granteeId', grantee_id,
        'granteeName', grantee_name,
        'granteeRole', grantee_role,
        'recordedAt', recorded_at
    ) ORDER BY recorded_at DESC, event_id DESC) FROM page_data), '[]'::JSONB);
END;
$$;

CREATE FUNCTION app_internal.read_photobook_source(
    p_session_hash TEXT,
    p_book_id UUID,
    p_source TEXT
)
RETURNS TABLE(
    id UUID,
    title TEXT,
    description TEXT,
    orientation TEXT,
    status TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT,
    pages JSONB,
    can_edit BOOLEAN,
    source TEXT,
    publication_id UUID,
    has_draft BOOLEAN,
    has_published BOOLEAN
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    current_book record;
    current_publication photobooks.photobook_publications%ROWTYPE;
    actor UUID;
    readable_draft BOOLEAN := FALSE;
    readable_published BOOLEAN := FALSE;

    safe_pages JSONB := '[]'::JSONB;
BEGIN
    IF p_session_hash IS NULL OR p_book_id IS NULL OR p_source IS NULL
        OR p_source NOT IN ('current', 'draft', 'published') THEN
        RAISE EXCEPTION 'invalid photobook read source' USING ERRCODE = '22023';
    END IF;

    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RETURN;
    END IF;

    SELECT * INTO current_book
    FROM app_internal.read_photobook(p_session_hash, p_book_id);
    IF NOT FOUND THEN
        RETURN;
    END IF;

    readable_draft := COALESCE(current_book.can_edit, FALSE);
    SELECT publication.* INTO current_publication
    FROM photobooks.photobooks book
    JOIN photobooks.photobook_publications publication
    ON publication.id = book.published_publication_id AND publication.book_id = book.id
    WHERE book.id = p_book_id AND book.status <> 'trashed'
        AND app_internal.can_read_resource(p_session_hash, book.id);
    readable_published := FOUND;

    IF p_source = 'draft' AND NOT readable_draft THEN
        RETURN;
    END IF;
    IF p_source = 'published' AND NOT readable_published THEN
        RETURN;
    END IF;

    IF p_source IN ('current', 'draft') AND readable_draft THEN

        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'id', snapshot.value->'id',
            'pageOrder', snapshot.value->'pageOrder',
            'title', snapshot.value->'title',
            'version', snapshot.value->'version',
            'accessMode', snapshot.value->'accessMode',
            'canManage', snapshot.value->'canManage',
            'content', CASE WHEN jsonb_typeof(snapshot.value#>'{content,templateSlotIds}') = 'array'
            AND jsonb_typeof(snapshot.value#>'{content,templateId}') = 'string'
            THEN jsonb_build_object(
            'templateId', snapshot.value#>'{content,templateId}',
            'templateSlotIds', (
            SELECT COALESCE(jsonb_agg(CASE WHEN EXISTS (
            SELECT 1 FROM jsonb_array_elements(visible.elements) AS layer(item)
            WHERE layer.item->'id' = slot.item
        ) THEN slot.item END ORDER BY slot.ordinal), '[]'::JSONB)
            FROM jsonb_array_elements(snapshot.value#>'{content,templateSlotIds}')
            WITH ORDINALITY AS slot(item, ordinal)
        )
        ) ELSE '{}'::JSONB END || jsonb_build_object(
            'background', CASE
            WHEN (snapshot.value#>'{content,background}')->>'type' = 'image'
            AND NOT EXISTS (
            SELECT 1 FROM media_library.media media
            WHERE media.id = CASE WHEN pg_input_is_valid((snapshot.value#>'{content,background}')->>
            'mediaId', 'uuid')
            THEN ((snapshot.value#>'{content,background}')->>'mediaId')::UUID END
            AND app_internal.can_read_resource(p_session_hash, media.id)
        ) THEN NULL
            ELSE snapshot.value#>'{content,background}' END,
            'elements', visible.elements
        )
        ) ORDER BY snapshot.ordinal), '[]'::JSONB)
        INTO safe_pages
        FROM jsonb_array_elements(current_book.pages) WITH ORDINALITY AS snapshot(value, ordinal)
        CROSS JOIN LATERAL (
            SELECT COALESCE(jsonb_agg(element.value ORDER BY element.ordinal), '[]'::JSONB) AS
            elements
            FROM jsonb_array_elements(CASE
            WHEN jsonb_typeof(snapshot.value#>'{content,elements}') = 'array'
            THEN snapshot.value#>'{content,elements}' ELSE '[]'::JSONB END)
            WITH ORDINALITY AS element(value, ordinal)
            WHERE (element.value->>'type' IS DISTINCT FROM 'image'
            OR EXISTS (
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
        ))
        ) visible;

        RETURN QUERY SELECT
        current_book.id, current_book.title, current_book.description, current_book.orientation,
            current_book.status, current_book.created_at, current_book.updated_at, current_book.version,
            safe_pages, current_book.can_edit,
            CASE WHEN readable_draft THEN 'draft'::TEXT ELSE 'published'::TEXT END,
            CASE WHEN readable_published THEN current_publication.id
            ELSE NULL::UUID END,
            readable_draft, readable_published;
        RETURN;
    END IF;

    RETURN QUERY SELECT
    current_publication.book_id,
        current_publication.title,
        current_publication.description,
        current_publication.orientation,
        'published'::TEXT,
        current_publication.published_at,
        current_publication.published_at,
        current_publication.publication_version,
        COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'id', page.id,
        'pageOrder', snapshot.value->'pageOrder',
        'title', snapshot.value->'title',
        'version', snapshot.value->'version',
        'accessMode', page.access_mode,
        'canManage', FALSE,
        'content', jsonb_build_object(
        'background', CASE
        WHEN (snapshot.value#>'{content,background}')->>'type' = 'image'
        AND NOT EXISTS (
        SELECT 1 FROM media_library.media media
        WHERE media.id = CASE WHEN pg_input_is_valid((snapshot.value#>'{content,background}')->>
        'mediaId', 'uuid')
        THEN ((snapshot.value#>'{content,background}')->>'mediaId')::UUID END
        AND app_internal.can_read_resource(p_session_hash, media.id)
    ) THEN NULL
        ELSE snapshot.value#>'{content,background}' END,
        'elements', visible.elements
    )
    ) ORDER BY snapshot.ordinal)
        FROM jsonb_array_elements(current_publication.pages) WITH ORDINALITY AS snapshot(value,
        ordinal)
        JOIN photobooks.pages page ON page.book_id = p_book_id AND page.id = (snapshot.value->>'id')::UUID
        CROSS JOIN LATERAL (
        SELECT COALESCE(jsonb_agg(element.value ORDER BY element.ordinal), '[]'::JSONB) AS elements
        FROM jsonb_array_elements(CASE
        WHEN jsonb_typeof(snapshot.value#>'{content,elements}') = 'array'
        THEN snapshot.value#>'{content,elements}' ELSE '[]'::JSONB END)
        WITH ORDINALITY AS element(value, ordinal)
        WHERE element.value->'hidden' IS DISTINCT FROM 'true'::JSONB
        AND (
        element.value->>'type' IN ('text', 'shape', 'sticker')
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
    ))
    )
    ) visible
        WHERE app_internal.can_read_photobook_page(p_session_hash, p_book_id, page.id)
        OR app_internal.can_read_published_photobook_page(p_session_hash, p_book_id, page.id)
    ), '[]'::JSONB),
        FALSE,
        'published'::TEXT,
        current_publication.id,
        readable_draft,
        readable_published;
END;
$$;
