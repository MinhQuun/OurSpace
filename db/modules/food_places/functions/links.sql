-- Food Places / Links

CREATE FUNCTION food_places.change_collection(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := (q->>'id')::UUID;
    op TEXT := q->>'op';
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    opt record;
    member UUID := (q->>'place')::UUID;
    peer UUID := (q->>'peer')::UUID;
    first_pos BIGINT;
    second_pos BIGINT;
    deleted TIMESTAMPTZ;
BEGIN
    IF op IN ('list.create', 'list.edit') AND
    (jsonb_typeof(q->'name') IS DISTINCT FROM 'string'
        OR COALESCE(jsonb_typeof(q->'description'), 'string') <> 'string') THEN
        RAISE EXCEPTION 'invalid name' USING ERRCODE = '22023';
    END IF;
    IF op = 'list.create' THEN
        target := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (target, 'M03', 'collection', actor);
        INSERT INTO food_places.collections(id, name, description, is_wishlist)
        VALUES (target, btrim(q->>'name'), COALESCE(q->>'description', ''), (q->>'wishlist')::BOOLEAN);
        RETURN target;
    END IF;
    IF op IN ('list.trash', 'list.restore', 'list.revoke', 'list.grant', 'list.archive',
        'list.unarchive')
        AND q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    IF op = 'list.restore' THEN
        SELECT deleted_at INTO deleted FROM account_platform.resources
        WHERE id = target AND owner_id = actor AND module = 'M03' AND kind = 'collection'
            AND version = rev FOR UPDATE;
        IF deleted IS NULL OR deleted+INTERVAL '30 days' <= clock_timestamp() THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE account_platform.resources SET deleted_at = NULL WHERE id = target;
        RETURN target;
    END IF;
    PERFORM food_places.require_access(h, target, 'collection',
        CASE WHEN op IN ('list.add', 'list.remove', 'list.note', 'list.move', 'list.edit') THEN
        'edit'
        WHEN op = 'list.revoke' THEN 'revoke' ELSE 'owner' END, rev);
    IF op IN ('list.add', 'list.remove', 'list.note', 'list.move', 'list.edit')
        AND NOT EXISTS (SELECT FROM food_places.collections WHERE id = target
        AND NOT is_archived) THEN
        RAISE EXCEPTION 'inactive' USING ERRCODE = '42501';
    END IF;
    CASE op
    WHEN 'list.grant' THEN
    SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
    WHERE role = q->>'role' AND space_id = (q->>'space')::UUID AND recipient_id = (q->>'recipient')::UUID;
    IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target, opt.space_id, opt.recipient_id,
        opt.role, rev, TRUE);
    WHEN 'list.revoke' THEN
        PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), target, (q->>'grant')::UUID,
            rev, TRUE);
        WHEN 'list.archive', 'list.unarchive', 'list.edit' THEN
            IF op = 'list.edit' THEN
                UPDATE food_places.collections SET name = btrim(q->>'name'), description = COALESCE(
                    q->>'description', '')
                WHERE id = target;
            ELSE
                UPDATE food_places.collections SET is_archived = (op = 'list.archive')
                    WHERE id = target;
            END IF;
            UPDATE account_platform.resources SET version = version+1
                WHERE id = target;
            WHEN 'list.trash' THEN
                UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
                WHERE resource_id = target AND revoked_at IS NULL;
                UPDATE account_platform.resources SET deleted_at = clock_timestamp()
                    WHERE id = target;
                WHEN 'list.add' THEN
                    -- The resource lock serializes appends. Adding another member does not invalidate
                    -- a concurrent append, and a hidden member cannot leak through a version counter.
                    IF jsonb_typeof(q->'places') IS DISTINCT FROM 'array'
                        OR jsonb_array_length(q->'places') = 0 THEN
                        RAISE EXCEPTION 'invalid members' USING ERRCODE = '22023';
                    END IF;
                    FOR member IN SELECT DISTINCT value::UUID FROM jsonb_array_elements_text(q->
                        'places') ORDER BY 1 LOOP
                        PERFORM food_places.require_access(h, member, 'place', 'read');
                        IF NOT EXISTS (SELECT FROM food_places.places
                            WHERE id = member AND NOT is_archived) THEN
                            RAISE EXCEPTION 'inactive' USING ERRCODE = '42501';
                        END IF;
                        INSERT INTO food_places.collection_entries(collection_id, place_id, added_by,
                            position)
                        SELECT target, member, actor, COALESCE(max(position), 0)+1
                        FROM food_places.collection_entries WHERE collection_id = target
                        ON CONFLICT(collection_id, place_id) DO NOTHING;
                    END LOOP;
                    WHEN 'list.move', 'list.note', 'list.remove' THEN
                        PERFORM food_places.require_access(h, member, 'place', 'read');
                        SELECT position INTO first_pos FROM food_places.collection_entries
                        WHERE collection_id = target AND place_id = member
                            AND revision = (q->>'revision')::UUID;
                        IF NOT FOUND THEN
                            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
                        END IF;
                        IF op = 'list.remove' THEN
                            DELETE FROM food_places.collection_entries
                                WHERE collection_id = target AND place_id = member;
                        ELSIF op = 'list.note' THEN
                            UPDATE food_places.collection_entries SET note = q->>'note', priority =
                                (q->>'priority')::SMALLINT,
                                revision = gen_random_uuid() WHERE collection_id = target
                                AND place_id = member;
                        ELSE
                            PERFORM food_places.require_access(h, peer, 'place', 'read');
                            SELECT position INTO second_pos FROM food_places.collection_entries
                            WHERE collection_id = target AND place_id = peer
                                AND revision = (q->>'peerRevision')::UUID;
                            IF NOT FOUND OR peer = member THEN
                                RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
                            END IF;
                            UPDATE food_places.collection_entries SET revision = gen_random_uuid(),
                                position = CASE WHEN place_id = member THEN second_pos
                                ELSE first_pos END
                            WHERE collection_id = target AND place_id IN (member, peer);
                        END IF;
                    ELSE
                        RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
                    END CASE;
                    RETURN target;
                    END
$$;

CREATE FUNCTION food_places.change_references(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    target UUID := (q->>'target')::UUID;
    kind TEXT := q->>'kind';
    result UUID;
    source UUID;
    usage_id UUID;
    media_id UUID;
    variant UUID;
BEGIN
    IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB OR kind NOT IN ('place', 'visit') THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    PERFORM food_places.require_access(h, target, kind, 'edit');
    IF op = 'media.attach' THEN
        media_id := (q->>'media')::UUID;
        variant := NULLIF(q->>'variant', '')::UUID;
        -- A shared consumer needs a source that each current recipient can open.
        IF EXISTS (SELECT FROM account_platform.resources c
            CROSS JOIN LATERAL (
            SELECT c.owner_id AS account_id UNION
            SELECT g.grantee_id FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
            WHERE g.resource_id = target AND g.revoked_at IS NULL
        ) audience
            WHERE c.id = target AND NOT EXISTS (
            SELECT FROM account_platform.resources m WHERE m.id = media_id
            AND m.deleted_at IS NULL
            AND (m.owner_id = audience.account_id OR EXISTS (
            SELECT FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s
            ON s.id = g.space_id AND s.state = 'active' WHERE g.resource_id = m.id
            AND g.grantee_id = audience.account_id AND g.revoked_at IS NULL)))) THEN
            RAISE EXCEPTION 'media sharing denied' USING ERRCODE = '42501';
        END IF;
        RETURN app_internal.register_media_usage_link(h, gen_random_uuid(), media_id, variant,
            'M03', target, target, kind, TRUE);
    ELSIF op = 'media.unlink' THEN
        DELETE FROM food_places.place_covers c WHERE c.place_id = target
            AND c.usage_id = (q->>'usage')::UUID;
        RETURN app_internal.revoke_media_usage_link_by_consumer(h, gen_random_uuid(),
            (q->>'usage')::UUID, 'M03', target, target, TRUE);
    ELSIF op = 'media.cover' AND kind = 'place' THEN
        usage_id := (q->>'usage')::UUID;
        IF NOT EXISTS (SELECT FROM media_library.media_usage_links u
            WHERE u.id = usage_id
            AND u.consumer_module = 'M03' AND u.consumer_resource_id = target
            AND u.placement_id = target AND u.usage_type = 'place'
            AND u.revoked_at IS NULL
            AND app_internal.can_read_resource(h, u.media_id)) THEN
            RAISE EXCEPTION 'media unavailable' USING ERRCODE = '42501';
        END IF;
        INSERT INTO food_places.place_covers(place_id, usage_id) VALUES (target, usage_id)
        ON CONFLICT(place_id) DO UPDATE SET usage_id = excluded.usage_id;
        RETURN usage_id;
    ELSIF op IN ('diary.create', 'diary.link', 'diary.unlink') AND kind = 'visit' THEN
        IF op = 'diary.create' THEN
            source := app_internal.create_diary_entry_with_metadata(h, gen_random_uuid(),
                (q->>'date')::DATE, q->>'title', COALESCE(q->>'body', ''), NULL, '{}'::TEXT[]);
        ELSE
            source := (q->>'diary')::UUID;
        END IF;
        IF NOT EXISTS (SELECT FROM app_internal.read_diary_entry(h, source)) THEN
            RAISE EXCEPTION 'diary unavailable' USING ERRCODE = '42501';
        END IF;
        IF op = 'diary.unlink' THEN
            DELETE FROM food_places.diary_links WHERE visit_id = target
                AND diary_id = source;
        ELSE
            INSERT INTO food_places.diary_links(visit_id, diary_id, linked_by)
            VALUES (target, source, actor) ON CONFLICT DO NOTHING;
        END IF;
        RETURN source;
    END IF;
    RAISE EXCEPTION 'invalid reference' USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION food_places.read_collections(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID := (q->>'collection')::UUID;
    result JSONB;
BEGIN
    IF target IS NULL THEN
        SELECT jsonb_build_object('lists', COALESCE(jsonb_agg(
            CASE WHEN r.deleted_at IS NULL THEN food_places.access_info(h, c.id)
            ELSE jsonb_build_object('id', c.id, 'version', r.version, 'deleted', r.deleted_at,
            'deadline', r.deleted_at+INTERVAL '30 days') END
            || jsonb_build_object('name', c.name, 'wishlist', c.is_wishlist,
            'description', c.description, 'archived', c.is_archived)
            ORDER BY c.name, c.id), '[]')) INTO result
        FROM food_places.collections c JOIN account_platform.resources r ON r.id = c.id
        WHERE app_internal.can_read_resource(h, c.id)
            OR (r.owner_id = actor AND r.deleted_at IS NOT NULL);
        RETURN result;
    END IF;
    IF NOT app_internal.can_read_resource(h, target) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    -- Never expose raw positions or count invisible memberships.
    SELECT food_places.access_info(h, c.id) || jsonb_build_object(
        'name', c.name, 'description', c.description, 'wishlist', c.is_wishlist, 'archived', c.is_archived,
        'entries', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('place', p.id, 'name', p.name, 'branch', p.details->>
        'branch',
        'mine', e.added_by = actor, 'revision', e.revision, 'priority', e.priority, 'note', e.note)
        ORDER BY e.position)
        FROM food_places.collection_entries e JOIN food_places.places p ON p.id = e.place_id
        WHERE e.collection_id = c.id AND app_internal.can_read_resource(h, p.id)
    ), '[]')) INTO result FROM food_places.collections c WHERE c.id = target;
    IF result IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN result;
END
$$;

CREATE FUNCTION food_places.read_integrations(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID := (q->>'target')::UUID;
BEGIN
    IF actor IS NULL OR NOT app_internal.can_read_resource(h, target)
        OR NOT EXISTS (
        SELECT FROM account_platform.resources r WHERE r.id = target
        AND r.module = 'M03'
        AND r.kind = CASE WHEN q->>'view' = 'trip_options' THEN 'place'
        ELSE 'visit' END
        AND r.deleted_at IS NULL) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF q->>'view' = 'trip_options' THEN
        RETURN jsonb_build_object('trips', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', t.id,
            'title', t.title) ORDER BY t.title)
            FROM travel_planner.trips t JOIN account_platform.resources r ON r.id = t.id
            WHERE r.deleted_at IS NULL AND (r.owner_id = actor OR EXISTS (
            SELECT FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON
            s.id = g.space_id
            WHERE g.resource_id = t.id AND g.grantee_id = actor AND g.role = 'editor'
            AND g.revoked_at IS NULL AND s.state = 'active'))), '[]'));
    END IF;
    RETURN jsonb_build_object('expenses', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', e.id, 'title', e.title, 'amount', budget_savings.expense_net_amount(e.id)::TEXT,
        'currency', e.currency) ORDER BY e.spent_on DESC, e.id)
        FROM budget_savings.expense_sources l JOIN budget_savings.expenses e ON e.id = l.expense_id
        JOIN account_platform.resources r ON r.id = e.id WHERE l.source_id = target
        AND l.source_kind = 'visit'
        AND e.status = 'confirmed' AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, e.id)),
        '[]'),
        'totals', COALESCE((SELECT jsonb_agg(jsonb_build_object('currency', v.currency, 'amount', v.amount::TEXT)
        ORDER BY v.currency) FROM (
        SELECT e.currency, sum(budget_savings.expense_net_amount(e.id)) amount
        FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id = e.id
        JOIN budget_savings.expense_sources l ON l.expense_id = e.id
        WHERE l.source_id = target AND l.source_kind = 'visit' AND e.status = 'confirmed'
        AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, e.id)
        GROUP BY e.currency
    ) v), '[]'),
        'options', CASE WHEN q->>'view' = 'expense_options' THEN COALESCE((
        SELECT jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title, 'amount', budget_savings.expense_net_amount
        (e.id)::TEXT, 'currency', e.currency)
        ORDER BY e.spent_on DESC, e.id) FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id = e.id WHERE r.owner_id = actor
        AND r.deleted_at IS NULL
        AND e.status = 'confirmed' AND app_internal.can_read_resource(h, e.id)
        AND NOT EXISTS (SELECT FROM budget_savings.expense_sources l
        WHERE l.expense_id = e.id AND l.source_id = target)
    ), '[]') ELSE '[]'::JSONB END);
END
$$;

CREATE FUNCTION food_places.read_references(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    result JSONB := food_places.read_references_base(h, q);
    missing JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id', m.usage_id, 'unavailable', TRUE)), '[]') INTO
        missing
    FROM food_places.missing_media_references m WHERE m.target_id = (q->>'target')::UUID
        AND NOT EXISTS (SELECT FROM media_library.media_usage_links u
        WHERE u.id = m.usage_id
        AND u.revoked_at IS NULL);
    RETURN jsonb_set(result, '{media}', (result->'media') || missing);
END
$$;

CREATE FUNCTION food_places.read_references_base(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := (q->>'target')::UUID;
    target_kind TEXT := q->>'kind';
    result JSONB;
BEGIN
    IF target_kind NOT IN ('place', 'visit') OR NOT EXISTS (SELECT
        FROM account_platform.resources
        WHERE id = target AND module = 'M03' AND resources.kind = target_kind
        AND deleted_at IS NULL)
        OR NOT app_internal.can_read_resource(h, target) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT jsonb_build_object('media', COALESCE((
        SELECT jsonb_agg(CASE WHEN app_internal.can_read_resource(h, u.media_id)
        AND m.id IS NOT NULL THEN jsonb_build_object('id', u.id, 'media', m.id, 'title', m.title,
        'variant', u.variant_id, 'mime', m.mime_type, 'cover', EXISTS (
        SELECT FROM food_places.place_covers c WHERE c.place_id = target
        AND c.usage_id = u.id))
        ELSE jsonb_build_object('id', u.id, 'unavailable', TRUE) END
        ORDER BY u.created_at, u.id)
        FROM media_library.media_usage_links u LEFT JOIN media_library.media m ON m.id = u.media_id
        WHERE u.consumer_module = 'M03' AND u.consumer_resource_id = target
        AND u.placement_id = target
        AND u.usage_type = target_kind AND u.revoked_at IS NULL), '[]'),
        'diaries', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', d.id, 'title', d.title,
        'date', d.event_date)
        ORDER BY d.event_date DESC, d.id) FROM food_places.diary_links l
        CROSS JOIN LATERAL app_internal.read_diary_entry(h, l.diary_id) d
        WHERE l.visit_id = target AND target_kind = 'visit'), '[]')) INTO result;
    RETURN result;
END
$$;
