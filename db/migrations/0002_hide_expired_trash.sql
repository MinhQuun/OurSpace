-- OP-01: hiding an expired entry must not dispatch any domain purge triggers.
ALTER TABLE account_platform.trashed_items
    ADD COLUMN hidden_at TIMESTAMPTZ,
    ADD CONSTRAINT hidden_items_stay_trashed CHECK (hidden_at IS NULL OR state = 'trashed');

CREATE INDEX trashed_items_hidden_by_source
    ON account_platform.trashed_items (source_id) WHERE hidden_at IS NOT NULL;

CREATE FUNCTION app_internal.hide_trashed_item(
    p_session_hash TEXT,
    p_command UUID,
    p_item UUID,
    p_module TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    res UUID;
BEGIN
    IF actor IS NULL OR p_command IS NULL OR p_item IS NULL THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_item, p_module)::TEXT, 'UTF8')), 'hex');
    PERFORM 1 FROM account_platform.trashed_items
        WHERE id = p_item AND owner_id = actor FOR UPDATE;
    SELECT * INTO prior FROM app_internal.command_receipts
        WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'trash.item.hide'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    UPDATE account_platform.trashed_items t SET hidden_at = clock_timestamp()
    WHERE t.id = p_item AND t.owner_id = actor AND t.state = 'trashed'
        AND t.hidden_at IS NULL AND (p_module IS NULL OR p_module = t.source_module)
        AND app_internal.trash_item_purgeable(
            t.id, t.source_module, t.source_type, t.source_id, t.trashed_at, t.expires_at,
            CASE WHEN t.source_module = 'M09' THEN app_internal.m09_now()
                ELSE clock_timestamp() END
        )
    RETURNING t.id INTO res;
    IF res IS NULL THEN
        RAISE EXCEPTION 'item not available' USING ERRCODE = '23505';
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'trash.item.hide', fingerprint, res);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'trash.item.hide', res);
    RETURN res;
END
$$;

CREATE FUNCTION app_internal.hide_expired_trashed_items(p_session_hash TEXT, p_items UUID[])
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    item UUID;
    updated BIGINT := 0;
BEGIN
    FOR item IN
        SELECT t.id FROM account_platform.trashed_items t
        JOIN app_internal.list_trashed_items_with_status(p_session_hash) visible ON visible.id = t.id
        WHERE t.id = ANY(p_items) AND t.owner_id = actor AND t.state = 'trashed'
            AND t.hidden_at IS NULL AND visible.is_purgeable
        ORDER BY t.id FOR UPDATE OF t
    LOOP
        PERFORM app_internal.hide_trashed_item(p_session_hash, gen_random_uuid(), item);
        updated := updated + 1;
    END LOOP;
    RETURN updated;
END
$$;

REVOKE ALL ON FUNCTION app_internal.hide_trashed_item(TEXT, UUID, UUID, TEXT),
    app_internal.hide_expired_trashed_items(TEXT, UUID[]) FROM PUBLIC;

-- Existing installations must lose interactive access to physical cleanup.
DO $roles$
BEGIN
    IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
        REVOKE EXECUTE ON FUNCTION app_internal.purge_trashed_item(TEXT, UUID, UUID),
            app_internal.purge_expired_trashed_items(TEXT),
            app_internal.m08_purge_trash(TEXT, UUID, UUID) FROM ourspace_runtime;
        GRANT EXECUTE ON FUNCTION app_internal.hide_trashed_item(TEXT, UUID, UUID, TEXT),
            app_internal.hide_expired_trashed_items(TEXT, UUID[]) TO ourspace_runtime;
    END IF;
END
$roles$;

CREATE OR REPLACE FUNCTION app_internal.list_trashed_items(p_session_hash TEXT)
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
    WHERE t.owner_id = app_internal.session_actor(p_session_hash) AND t.state = 'trashed' AND t.hidden_at IS NULL
        AND (t.expires_at > CASE WHEN t.source_module = 'M09' THEN app_internal.m09_now()
        ELSE clock_timestamp() END
        OR (t.source_module, t.source_type) IN (('M01', 'photobook'), ('M02', 'album'), ('M04',
        'trip')))
    ORDER BY t.trashed_at DESC, t.id;
$$;

CREATE OR REPLACE FUNCTION app_internal.list_trashed_items_with_status(p_session_hash TEXT)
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
        AND t.state = 'trashed' AND t.hidden_at IS NULL
        AND (t.expires_at > c.checked_at
        OR (t.source_module, t.source_type) IN (('M01', 'photobook'), ('M02', 'album'), ('M04',
        'trip')))
    ORDER BY t.trashed_at DESC, t.id;
$$;

CREATE OR REPLACE FUNCTION app_internal.read_storage_overview(p_session_hash TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_media JSONB;
    v_modules JSONB;
    v_trash_count BIGINT := 0;
BEGIN
    IF v_actor IS NULL THEN
        RETURN NULL;
    END IF;

    -- Reuse M02 owner-only storage dashboard (never leaks Partner bytes or Secret assets).
    SELECT jsonb_build_object(
        'photoCount', COALESCE(d.photo_count, 0),
        'videoCount', COALESCE(d.video_count, 0),
        'logicalAssetCount', COALESCE(d.logical_asset_count, 0),
        'trashAssetCount', COALESCE(d.trash_asset_count, 0),
        'originalBytes', COALESCE(d.original_bytes, 0),
        'previewVariantBytes', COALESCE(d.preview_variant_bytes, 0),
        'trashBytes', COALESCE(d.trash_bytes, 0),
        'totalBytes', COALESCE(d.total_bytes, 0)
    )
    INTO v_media
    FROM app_internal.media_storage_dashboard(p_session_hash) d;
    IF v_media IS NULL THEN
        v_media := jsonb_build_object(
            'photoCount', 0, 'videoCount', 0, 'logicalAssetCount', 0, 'trashAssetCount', 0,
            'originalBytes', 0, 'previewVariantBytes', 0, 'trashBytes', 0, 'totalBytes', 0
        );
    END IF;

    -- Cross-module visible item counts (strictly excludes unauthorized, deleted, and conditional/Secret items).
    WITH counts AS (
        SELECT r.module, count(*)::BIGINT AS item_count
        FROM account_platform.resources r
        WHERE r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, r.id)
        AND (
        r.module <> 'M01'
        OR r.kind <> 'photobook'
        OR r.owner_id = v_actor
        OR EXISTS (
        SELECT 1 FROM photobooks.photobooks pb
        WHERE pb.id = r.id AND pb.status = 'published' AND pb.published_publication_id IS NOT NULL
    )
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE g.resource_id = r.id AND g.grantee_id = v_actor
        AND g.role = 'editor' AND g.revoked_at IS NULL
        AND (
        s.state = 'active'
        OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > clock_timestamp())
    )
    )
    )
        AND (
        r.module <> 'M01'
        OR r.kind <> 'diary_entry'
        OR r.owner_id = v_actor
        OR EXISTS (
        SELECT 1 FROM photobooks.diary_entries de
        WHERE de.id = r.id AND de.status = 'published'
    )
    )
        GROUP BY r.module
    ),
        mods(module) AS (
        VALUES ('M01'), ('M02'), ('M03'), ('M04'), ('M05'), ('M06'), ('M07'), ('M08')
    )
    SELECT jsonb_object_agg(m.module, COALESCE(c.item_count, 0) ORDER BY m.module)
    INTO v_modules
    FROM mods m
    LEFT JOIN counts c ON c.module = m.module;

    -- M09 visible comments count (caller's own active comments on currently readable targets).
    v_modules := v_modules || jsonb_build_object(
        'M09',
        (
        SELECT count(*)::BIGINT
        FROM couple_interaction.comments
        cm
        WHERE cm.author_id = v_actor
        AND cm.state = 'active'
        AND app_internal.m09_target_extra_acl(v_actor, cm.source_module, cm.target_type, cm.target_id)
        AND EXISTS (
        SELECT 1
        FROM app_internal.m09_resolve_target(p_session_hash, cm.source_module, cm.target_type, cm.target_id)
        rt
        WHERE rt.allowed_view
    )
    )
    );

    SELECT count(*)::BIGINT INTO v_trash_count
    FROM account_platform.trashed_items t
    WHERE t.owner_id = v_actor AND t.state = 'trashed' AND t.hidden_at IS NULL;

    RETURN jsonb_build_object(
        'accountId', v_actor,
        'media', v_media,
        'moduleCounts', v_modules,
        'trashCount', v_trash_count,
        'excludesPartnerPrivate', TRUE,
        'excludesUnopenedSecrets', TRUE
    );
END;
$$;

CREATE OR REPLACE FUNCTION bucket_list.change_item(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q ->> 'op';
    target UUID := (q ->> 'id')::UUID;
    rev BIGINT := (q ->> 'version')::BIGINT;
    requested_scope TEXT;
    job_id UUID;
    trash_id UUID;
BEGIN
    IF op = 'trash' THEN
        RETURN bucket_list.trash_item(h, actor, target, rev);
    ELSIF op = 'restore' THEN
        SELECT ti.id INTO trash_id
        FROM account_platform.trashed_items ti
        JOIN account_platform.resources r ON r.id = ti.source_id
        WHERE ti.source_id = target AND ti.source_module = 'M06'
            AND ti.owner_id = actor AND ti.state = 'trashed' AND ti.hidden_at IS NULL
            AND r.deleted_at IS NOT NULL AND r.version = rev
        ORDER BY ti.trashed_at DESC
        LIMIT 1;
        IF trash_id IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE account_platform.trashed_items SET state = 'restored'
            WHERE id = trash_id;
        RETURN target;
    ELSIF op = 'purge' THEN
        IF q -> 'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        SELECT ti.id INTO trash_id
        FROM account_platform.trashed_items ti
        JOIN account_platform.resources r ON r.id = ti.source_id
        WHERE ti.source_id = target AND ti.source_module = 'M06'
            AND ti.owner_id = actor AND ti.state = 'trashed' AND ti.hidden_at IS NULL
            AND r.deleted_at IS NOT NULL AND r.version = rev
        ORDER BY ti.trashed_at DESC
        LIMIT 1;
        IF trash_id IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE account_platform.trashed_items SET hidden_at = clock_timestamp()
        WHERE id = trash_id AND state = 'trashed' AND hidden_at IS NULL
            AND GREATEST(expires_at, trashed_at + INTERVAL '720 hours') <= clock_timestamp();
        IF NOT FOUND THEN
            RAISE EXCEPTION 'trash transition unavailable' USING ERRCODE = '23505';
        END IF;
        RETURN target;
    ELSIF op = 'export.create' THEN
        IF q -> 'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        requested_scope := COALESCE(NULLIF(q ->> 'scope', ''), 'all');
        IF requested_scope NOT IN ('all', 'personal', 'shared', 'item') THEN
            RAISE EXCEPTION 'invalid scope' USING ERRCODE = '22023';
        END IF;
        IF requested_scope = 'item' THEN
            IF target IS NULL OR NOT app_internal.can_read_resource(h, target) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        ELSE
            target := NULL;
        END IF;
        job_id := gen_random_uuid();
        INSERT INTO account_platform.export_jobs(id, account_id, scope, status, result_ref,
            completed_at)
        VALUES (
            job_id,
            actor,
            CASE WHEN requested_scope = 'shared' OR (target IS NOT NULL
            AND bucket_list.item_is_shared(target))
            THEN 'shared' ELSE 'personal' END,
            'completed',
            'm06.bucket_list:' || job_id,
            clock_timestamp()
        );
        INSERT INTO bucket_list.export_requests(job_id, item_id, scope)
        VALUES (job_id, target, requested_scope);
        RETURN job_id;
    END IF;
    RETURN bucket_list.change_without_recovery(h, actor, q);
END
$$;

CREATE OR REPLACE FUNCTION bucket_list.read_items(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID := (q->>'id')::UUID;
    result JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT jsonb_agg(
        (CASE WHEN r.deleted_at IS NULL THEN bucket_list.item_access_info(h, i.id)
        ELSE jsonb_build_object('id', i.id, 'role', 'owner', 'version', r.version,
        'deleted', r.deleted_at, 'expires', r.deleted_at+INTERVAL '30 days') END)
        || jsonb_build_object('kind', r.kind, 'title', i.title, 'description', i.description,
        'category', i.category, 'tags', i.tags, 'priority', i.priority, 'timeframe', i.timeframe,
        'status', i.status, 'fulfilledDate', i.fulfilled_date, 'fulfillmentNote', i.fulfillment_note,
        'archived', i.is_archived, 'updated', i.updated_at,
        'members', CASE WHEN r.kind = 'collection' THEN COALESCE((
        SELECT jsonb_agg(m.wish_id ORDER BY m.position)
        FROM bucket_list.memberships m
        WHERE m.collection_id = i.id AND app_internal.can_read_resource(h, m.wish_id)
    ), '[]') END,
        'history', CASE WHEN target IS NOT NULL THEN (
        SELECT jsonb_agg(jsonb_build_object('action', e.action, 'time', e.recorded_at,
        'by', CASE WHEN e.actor_id = actor THEN 'Bạn' ELSE 'Người đồng hành' END,
        'details', e.details) ORDER BY e.recorded_at DESC)
        FROM bucket_list.history e WHERE e.item_id = i.id
    ) END)
        ORDER BY i.updated_at DESC, i.id)
    INTO result FROM bucket_list.items i JOIN account_platform.resources r ON i.id = r.id
    WHERE r.module = 'M06' AND NOT EXISTS (
            SELECT FROM account_platform.trashed_items ti
            WHERE ti.source_id = i.id AND ti.source_module = 'M06' AND ti.hidden_at IS NOT NULL
        ) AND (target IS NULL OR i.id = target)
        AND ((r.deleted_at IS NULL AND app_internal.can_read_resource(h, i.id))
        OR (r.deleted_at IS NOT NULL AND r.owner_id = actor));
    IF target IS NOT NULL AND result IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN COALESCE(result, '[]');
END
$$;

CREATE OR REPLACE FUNCTION bucket_list.search_items(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    section_filter TEXT := COALESCE(NULLIF(q ->> 'section', ''), 'active');
    sort_mode TEXT := COALESCE(NULLIF(q ->> 'sort', ''), 'updated');
    lim INTEGER := LEAST(100, GREATEST(1, COALESCE(NULLIF(q ->> 'limit', '')::INT, 24)));
    off INTEGER := GREATEST(0, COALESCE(NULLIF(q ->> 'offset', '')::INT, 0));
    visible_categories JSONB;
    total_count INTEGER;
    rows_json JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(cat ORDER BY lower(cat)), '[]'::JSONB) INTO visible_categories
    FROM (
        SELECT DISTINCT btrim(i.category) AS cat
        FROM bucket_list.items i
        JOIN account_platform.resources r ON r.id = i.id
        WHERE r.module = 'M06' AND NOT EXISTS (
            SELECT FROM account_platform.trashed_items ti
            WHERE ti.source_id = i.id AND ti.source_module = 'M06' AND ti.hidden_at IS NOT NULL
        ) AND btrim(i.category) <> ''
        AND ((section_filter = 'trash' AND r.deleted_at IS NOT NULL
        AND r.owner_id = actor)
        OR (section_filter = 'archive' AND r.deleted_at IS NULL AND i.is_archived
        AND app_internal.can_read_resource(h, i.id))
        OR (section_filter = 'active' AND r.deleted_at IS NULL AND NOT i.is_archived
        AND app_internal.can_read_resource(h, i.id)))
    ) cats;

    WITH matched AS MATERIALIZED (
        SELECT i.id, i.title, i.updated_at, g.deadline_date
        FROM bucket_list.items i
        JOIN account_platform.resources r ON r.id = i.id
        LEFT JOIN bucket_list.goals g ON g.id = i.id
        WHERE r.module = 'M06' AND NOT EXISTS (
            SELECT FROM account_platform.trashed_items ti
            WHERE ti.source_id = i.id AND ti.source_module = 'M06' AND ti.hidden_at IS NOT NULL
        )
        AND bucket_list.item_matches_search(h, actor, i, r, q)
    ), ordered AS (
        SELECT id, row_number() OVER (
        ORDER BY
        CASE WHEN sort_mode = 'title' THEN lower(title) END ASC,
        CASE WHEN sort_mode = 'deadline' THEN deadline_date END ASC NULLS LAST,
        updated_at DESC,
        id
    ) AS pos
        FROM matched
    ), paged AS (
        SELECT id, pos FROM ordered ORDER BY pos LIMIT lim OFFSET off
    )
    SELECT
    (SELECT count(*)::INT FROM matched),
        COALESCE((
        SELECT jsonb_agg(bucket_list.project_item(h, entry) ORDER BY p.pos)
        FROM paged p
        CROSS JOIN LATERAL (
        SELECT bucket_list.read_items(h, jsonb_build_object('id', p.id)) -> 0 AS entry
    ) row_data
    ), '[]'::JSONB)
    INTO total_count, rows_json;

    RETURN jsonb_build_object(
        'count', total_count,
        'limit', lim,
        'offset', off,
        'categories', visible_categories,
        'items', rows_json
    );
EXCEPTION
    WHEN data_exception THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END
$$;

CREATE OR REPLACE FUNCTION app_internal.write_bucket_list_0354(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    recorded_action TEXT := CASE WHEN q->>'op' = 'purge' THEN 'trash.item.hide'
        ELSE COALESCE(q->>'op', 'unknown') END;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR octet_length(q::TEXT) > 65536 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('bucket:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M06' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF NOT app_internal.can_read_resource(h, prior.result_ref)
            AND NOT EXISTS (
            SELECT FROM account_platform.resources WHERE id = prior.result_ref
            AND owner_id = actor AND module = 'M06'
        ) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;

    target := bucket_list.change_item(h, actor, q);
    IF NOT EXISTS (
        SELECT FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = h
        AND expires_at > clock_timestamp() AND revoked_at IS NULL
    ) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M06', recorded_action, fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M06', recorded_action, target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;
