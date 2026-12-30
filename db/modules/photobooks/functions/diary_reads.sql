-- Photobooks / Diary Reads

CREATE FUNCTION app_internal.browse_diary(p_session_hash TEXT, p_filter JSONB)
RETURNS SETOF JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    target UUID := (p_filter->>'entryId')::UUID;
    first_day DATE := (p_filter->>'from')::DATE;
    last_day DATE := (p_filter->>'to')::DATE;
    sort_order TEXT := COALESCE(p_filter->>'sort', 'event');
    desired_status TEXT := COALESCE(p_filter->>'status', 'active');
    author TEXT := COALESCE(p_filter->>'author', 'all');
    access_filter TEXT := COALESCE(p_filter->>'access', 'all');
    cursor_instant TIMESTAMPTZ := (p_filter->>'before')::TIMESTAMPTZ;
    cursor_id UUID := (p_filter->>'beforeId')::UUID;
    partner_space UUID;
BEGIN
    IF actor IS NULL THEN
        RETURN;
    END IF;
    IF p_filter IS NULL OR jsonb_typeof(p_filter) <> 'object'
        OR p_filter-ARRAY['entryId', 'from', 'to', 'sort', 'status', 'author', 'access', 'before',
        'beforeId', 'query', 'mood', 'tag', 'place'] <> '{}'::JSONB
        OR (cursor_instant IS NULL) <> (cursor_id IS NULL) OR first_day > last_day
        OR sort_order NOT IN ('event', 'created') OR author NOT IN ('all', 'mine', 'partner')
        OR access_filter NOT IN ('all', 'private', 'shared')
        OR desired_status NOT IN ('active', 'draft', 'published', 'archived', 'trashed')
        OR length(p_filter::TEXT) > 4000 THEN
        RAISE EXCEPTION 'Invalid Diary filters' USING ERRCODE = '22023';
    END IF;
    SELECT s.id INTO partner_space FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships mine ON mine.space_id = s.id
        AND mine.account_id = actor
    JOIN account_platform.couple_memberships peer ON peer.space_id = s.id
        AND peer.account_id <> actor
    JOIN account_platform.accounts a ON a.id = peer.account_id AND a.state = 'active'
    WHERE s.state = 'active' ORDER BY s.id LIMIT 1;

    RETURN QUERY
    WITH permitted AS MATERIALIZED (
        SELECT e.*, e.owner_id = actor AS mine, grants.is_shared,
        CASE WHEN sort_order = 'created' THEN e.created_at ELSE e.event_date::TIMESTAMP AT TIME ZONE
        'UTC' END AS sort_key
        FROM photobooks.diary_entries e
        JOIN account_platform.resources r ON r.id = e.id AND r.owner_id = e.owner_id
        CROSS JOIN LATERAL (SELECT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = e.id AND g.revoked_at IS NULL AND g.role IN ('viewer', 'commenter',
        'editor')
        AND (e.owner_id = actor OR g.grantee_id = actor)
    ) AS is_shared) grants
        WHERE (target IS NULL OR target = e.id) AND r.kind = 'diary_entry'
        AND r.module = 'M01' AND r.access_mode = 'standard'
        AND ((r.deleted_at IS NULL AND e.status <> 'trashed' AND (
        e.owner_id = actor OR (e.status = 'published' AND grants.is_shared
        AND app_internal.can_read_resource(p_session_hash, e.id))
    )) OR (e.owner_id = actor AND e.status = 'trashed' AND r.deleted_at IS NOT NULL
        AND desired_status = 'trashed' AND EXISTS (
        SELECT 1 FROM account_platform.trashed_items t WHERE t.source_id = e.id
        AND t.owner_id = actor
        AND t.source_module = 'M01' AND t.source_type = 'diary_entry'
        AND t.state = 'trashed'
        AND t.expires_at > statement_timestamp()
    )))
    ), matched AS (
        SELECT p.* FROM permitted p
        WHERE (target IS NOT NULL OR CASE WHEN desired_status = 'active' THEN p.status IN ('draft',
        'published') ELSE desired_status = p.status END)
        AND (author = 'all' OR p.mine = (author = 'mine'))
        AND (access_filter = 'all' OR p.is_shared = (access_filter = 'shared'))
        AND (first_day IS NULL OR p.event_date >= first_day) AND (last_day IS NULL
        OR p.event_date <= last_day)
        AND (NOT p_filter?'query' OR strpos(lower(concat_ws(' ', p.title, p.body, p.mood, p.place_label,
        array_to_string(p.tags, ' '))), lower(p_filter->>'query')) > 0)
        AND (NOT p_filter?'mood' OR lower(p.mood) = lower(p_filter->>'mood'))
        AND (NOT p_filter?'tag' OR EXISTS (SELECT 1 FROM unnest(p.tags) tag
        WHERE lower(tag) = lower(p_filter->>'tag')))
        AND (NOT p_filter?'place' OR strpos(lower(p.place_label), lower(p_filter->>'place')) > 0)
        AND (cursor_id IS NULL OR (p.sort_key, p.id) < (cursor_instant, cursor_id))
        ORDER BY p.sort_key DESC, p.id DESC LIMIT 26
    )
    SELECT jsonb_build_object(
        'id', p.id, 'eventDate', p.event_date, 'createdAt', p.created_at, 'updatedAt', p.updated_at,
        'version', p.version,
        'place', p.place_label, 'title', p.title, 'body', CASE WHEN target IS NULL THEN LEFT(p.body,
        220) ELSE p.body END,
        'mood', p.mood, 'tags', p.tags, 'status', p.status, 'mine', p.mine, 'shared', p.is_shared,
        'sortKey', p.sort_key,
        'shareSpace', CASE WHEN p.mine AND target IS NOT NULL AND p.status = 'published'
        AND NOT p.is_shared THEN partner_space END,
        'media', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('id', visible.media_id, 'variantId', visible.variant_id,
        'title', visible.title, 'type', visible.mime_type)
        ORDER BY visible.created_at, visible.id)
        FROM (
        SELECT u.id, u.media_id, u.variant_id, m.title, m.mime_type, u.created_at
        FROM media_library.media_usage_links u JOIN media_library.media m ON m.id = u.media_id
        WHERE p.status <> 'trashed' AND u.consumer_module = 'M01' AND u.consumer_resource_id = p.id
        AND u.placement_id = p.id AND u.usage_type = 'diary_entry'
        AND u.revoked_at IS NULL
        AND app_internal.can_read_resource(p_session_hash, m.id)
        AND (u.variant_id IS NULL OR EXISTS (
        SELECT 1 FROM media_library.media_variants v WHERE v.media_id = m.id
        AND v.id = u.variant_id AND v.state = 'ready'))
        ORDER BY u.created_at, u.id LIMIT CASE WHEN target IS NULL THEN 1
        ELSE NULL END
    ) visible
    ), '[]'::JSONB)
    ) FROM matched p ORDER BY p.sort_key DESC, p.id DESC;
END;
$$;

CREATE FUNCTION app_internal.list_diary_entries(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    event_date DATE,
    title TEXT,
    body TEXT,
    status TEXT,
    published_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.id, e.event_date, e.title, e.body, e.status, e.published_at, e.created_at, e.updated_at,
        e.version
    FROM photobooks.diary_entries e JOIN account_platform.resources r ON r.id = e.id
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
    WHERE caller.actor IS NOT NULL AND r.owner_id = caller.actor AND r.module = 'M01'
        AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
    ORDER BY e.event_date DESC, e.id DESC LIMIT 200
$$;

CREATE FUNCTION app_internal.list_diary_entries_editor_page(
    p_session_hash TEXT,
    p_before_event_date DATE,
    p_before_id UUID,
    p_page_size INTEGER
)
RETURNS TABLE(
    id UUID,
    event_date DATE,
    title TEXT,
    body TEXT,
    mood TEXT,
    tags TEXT[],
    status TEXT,
    published_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
BEGIN
    IF p_page_size IS NULL OR p_page_size < 1 OR p_page_size > 100
        OR ((p_before_event_date IS NULL) <> (p_before_id IS NULL)) THEN
        RAISE EXCEPTION 'invalid Diary page cursor' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT e.id, e.event_date, e.title, e.body, e.mood, e.tags, e.status, e.published_at,
        e.created_at, e.updated_at, e.version
    FROM photobooks.diary_entries e JOIN account_platform.resources r ON r.id = e.id
    WHERE r.owner_id = actor AND r.module = 'M01' AND r.kind = 'diary_entry'
        AND r.deleted_at IS NULL
        AND e.status IN ('draft', 'published')
        AND (p_before_id IS NULL OR (e.event_date, e.id) < (p_before_event_date, p_before_id))
    ORDER BY e.event_date DESC, e.id DESC
    LIMIT p_page_size+1;
END
$$;

CREATE FUNCTION app_internal.list_diary_entries_page(
    p_session_hash TEXT,
    p_before_event_date DATE,
    p_before_id UUID,
    p_page_size INTEGER
)
RETURNS TABLE(
    id UUID,
    event_date DATE,
    title TEXT,
    body TEXT,
    status TEXT,
    published_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
BEGIN
    IF p_page_size IS NULL OR p_page_size < 1 OR p_page_size > 100
        OR ((p_before_event_date IS NULL) <> (p_before_id IS NULL)) THEN
        RAISE EXCEPTION 'invalid Diary page cursor' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT e.id, e.event_date, e.title, e.body, e.status, e.published_at, e.created_at, e.updated_at,
        e.version
    FROM photobooks.diary_entries e JOIN account_platform.resources r ON r.id = e.id
    WHERE r.owner_id = actor AND r.module = 'M01' AND r.kind = 'diary_entry'
        AND r.deleted_at IS NULL
        AND (p_before_id IS NULL OR (e.event_date, e.id) < (p_before_event_date, p_before_id))
    ORDER BY e.event_date DESC, e.id DESC
    LIMIT p_page_size+1;
END
$$;

CREATE FUNCTION app_internal.preview_diary_snapshot(
    p_session_hash TEXT,
    p_entry UUID,
    p_book UUID,
    p_page UUID,
    p_media UUID[]
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    entry photobooks.diary_entries%ROWTYPE;
    book photobooks.photobooks%ROWTYPE;
    page photobooks.pages%ROWTYPE;
    readers UUID[];
    audience JSONB;
    attachments JSONB;
    state JSONB;
BEGIN
    IF actor IS NULL OR p_entry IS NULL OR p_book IS NULL OR p_media IS NULL
        OR cardinality(p_media) > 30
        OR cardinality(p_media) <> (SELECT count(DISTINCT id) FROM unnest(p_media) AS selected(id))
        THEN
        RAISE EXCEPTION 'invalid snapshot preview' USING ERRCODE = '22023';
    END IF;
    SELECT e.* INTO entry FROM photobooks.diary_entries e
    JOIN account_platform.resources r ON r.id = e.id
    WHERE e.id = p_entry AND r.module = 'M01' AND r.kind = 'diary_entry'
        AND e.owner_id = actor AND r.owner_id = actor AND r.deleted_at IS NULL
        AND e.status NOT IN ('archived', 'trashed');
    IF NOT FOUND THEN
        RAISE EXCEPTION 'snapshot source denied' USING ERRCODE = '42501';
    END IF;

    SELECT b.* INTO book FROM photobooks.photobooks b
    WHERE b.id = p_book AND b.status NOT IN ('archived', 'trashed')
        AND app_internal.can_read_resource(p_session_hash, b.id)
        AND (b.owner_id = actor OR EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = b.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL
    ));
    IF NOT FOUND THEN
        RAISE EXCEPTION 'snapshot book denied' USING ERRCODE = '42501';
    END IF;
    IF p_page IS NOT NULL THEN
        SELECT p.* INTO page FROM photobooks.pages p
        JOIN account_platform.resources r ON r.id = p.id AND r.deleted_at IS NULL
        WHERE p.id = p_page AND p.book_id = p_book
            AND app_internal.can_read_photobook_page(p_session_hash, p_book, p_page)
            AND (book.owner_id = actor OR p.access_mode = 'inherited'
            OR EXISTS (
            SELECT FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
            WHERE g.resource_id = p.id AND g.grantee_id = actor AND g.role = 'editor'
            AND g.revoked_at IS NULL
        ));
        IF NOT FOUND THEN
            RAISE EXCEPTION 'snapshot page denied' USING ERRCODE = '42501';
        END IF;
    END IF;

    SELECT array_agg(a.id ORDER BY a.id), jsonb_agg(jsonb_build_object(
        'self', a.id = actor, 'owner', a.id = book.owner_id,
        'name', COALESCE(profile.display_name, 'Người đồng hành')
    ) ORDER BY a.id) INTO readers, audience
    FROM account_platform.accounts a
    LEFT JOIN account_platform.profiles profile ON profile.user_id = a.id
    WHERE a.state = 'active' AND CASE WHEN p_page IS NULL
    THEN app_internal.resource_actor_can_read(a.id, p_book)
    ELSE app_internal.photobook_actor_can_read_page(a.id, p_book, p_page) END;
    IF readers IS NULL OR NOT (actor = ANY(readers)) THEN
        RAISE EXCEPTION 'snapshot audience denied' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', u.id, 'mediaId', u.media_id, 'variantId', u.variant_id, 'title', u.media_title
    ) ORDER BY u.id), '[]'::JSONB) INTO attachments
    FROM app_internal.read_diary_media_usage_links(p_session_hash, p_entry) u
    WHERE u.id = ANY(p_media) AND NOT EXISTS (
        SELECT FROM unnest(readers) AS reader(id)
        WHERE NOT app_internal.media_actor_can_read(reader.id, u.media_id)
    );
    IF jsonb_array_length(attachments) <> cardinality(p_media) THEN
        RAISE EXCEPTION 'snapshot media denied' USING ERRCODE = '42501';
    END IF;
    state := jsonb_build_object('entryVersion', entry.version, 'bookVersion', book.version::TEXT,
        'pageVersion', page.version, 'accessMode', COALESCE(page.access_mode, 'inherited'),
        'title', COALESCE(page.title, 'Page mới'), 'bookTitle', book.title, 'readers', audience,
        'text', entry.event_date::TEXT || E'\n' || COALESCE(entry.title, '') || E'\n\n' || entry.body,
        'media', attachments);
    RETURN state || jsonb_build_object('confirmation', encode(sha256(convert_to(
        jsonb_build_array(actor, p_entry, p_book, p_page, readers, state)::TEXT, 'UTF8')), 'hex'));
END;
$$;

CREATE FUNCTION app_internal.read_diary_entry(p_session_hash TEXT, p_entry_id UUID)
RETURNS TABLE(
    id UUID,
    event_date DATE,
    title TEXT,
    body TEXT,
    status TEXT,
    published_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.id, e.event_date, e.title, e.body, e.status, e.published_at, e.created_at, e.updated_at,
        e.version
    FROM photobooks.diary_entries e JOIN account_platform.resources r ON r.id = e.id
    WHERE e.id = p_entry_id AND r.owner_id = app_internal.session_actor(p_session_hash)
        AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
$$;

CREATE FUNCTION app_internal.read_diary_entry_editor(p_session_hash TEXT, p_entry_id UUID)
RETURNS TABLE(
    id UUID,
    event_date DATE,
    title TEXT,
    body TEXT,
    mood TEXT,
    tags TEXT[],
    status TEXT,
    published_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.id, e.event_date, e.title, e.body, e.mood, e.tags, e.status, e.published_at,
        e.created_at, e.updated_at, e.version
    FROM photobooks.diary_entries e
    JOIN account_platform.resources r ON r.id = e.id
    WHERE e.id = p_entry_id AND r.owner_id = app_internal.session_actor(p_session_hash)
        AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
$$;

CREATE FUNCTION app_internal.read_diary_history(
    p_session_hash TEXT,
    p_entry UUID,
    p_before BIGINT
)
RETURNS SETOF JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object('version', h.version, 'eventDate', h.event_date, 'updatedAt', h.updated_at,
        'title', h.title, 'body', h.body, 'mood', h.mood, 'tags', h.tags, 'place', h.place_label,
        'status', h.status)
    FROM photobooks.diary_entry_history h JOIN photobooks.diary_entries e ON e.id = h.entry_id
    JOIN account_platform.resources r ON r.id = e.id AND r.owner_id = e.owner_id
    WHERE e.id = p_entry AND e.owner_id = app_internal.session_actor(p_session_hash)
        AND r.kind = 'diary_entry' AND r.module = 'M01' AND r.access_mode = 'standard'
        AND r.deleted_at IS NULL AND e.status <> 'trashed' AND (p_before IS NULL
        OR h.version < p_before)
    ORDER BY h.version DESC LIMIT 11
$$;

CREATE FUNCTION app_internal.read_diary_media_usage_links(
    p_session_hash TEXT,
    p_entry_id UUID
)
RETURNS TABLE(
    id UUID,
    media_id UUID,
    variant_id UUID,
    media_title TEXT,
    mime_type TEXT,
    byte_size BIGINT,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT u.id, u.media_id, u.variant_id, m.title, m.mime_type, COALESCE(original.byte_size, 0)::BIGINT,
        u.created_at
    FROM media_library.media_usage_links u
    JOIN media_library.media m ON m.id = u.media_id
    JOIN account_platform.resources source_resource ON source_resource.id = m.id
    JOIN account_platform.resources diary_resource ON diary_resource.id = u.consumer_resource_id
    LEFT JOIN media_library.media_variants v ON v.id = u.variant_id
        AND v.media_id = u.media_id
    LEFT JOIN LATERAL (
        SELECT b.byte_size FROM app_internal.binary_objects b
        WHERE b.resource_id = m.id AND b.purpose = 'original'
        ORDER BY b.created_at LIMIT 1
    ) original ON TRUE
    WHERE u.consumer_module = 'M01' AND u.consumer_resource_id = p_entry_id
        AND u.placement_id = p_entry_id AND u.usage_type = 'diary_entry'
        AND u.revoked_at IS NULL
        AND source_resource.module = 'M02' AND source_resource.kind = 'media'
        AND source_resource.deleted_at IS NULL AND source_resource.access_mode = 'standard'
        AND diary_resource.deleted_at IS NULL
        AND (u.variant_id IS NULL OR v.state = 'ready')
        AND app_internal.can_read_resource(p_session_hash, u.media_id)
        AND app_internal.can_read_media_usage_consumer(p_session_hash, u.consumer_module, u.consumer_resource_id)
    ORDER BY u.created_at, u.id
$$;
