-- Bucket List / Boards

CREATE FUNCTION bucket_list.attach_wish(h TEXT, actor UUID, target UUID, q JSONB)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    wish UUID := (q->>'wish')::UUID;
    plan BOOLEAN := COALESCE((q->>'plan')::BOOLEAN, FALSE);
    another BOOLEAN := COALESCE((q->>'another')::BOOLEAN, FALSE);
    r account_platform.resources;
BEGIN
    IF wish IS NULL OR wish = target THEN
        RAISE EXCEPTION 'invalid wish' USING ERRCODE = '22023';
    END IF;
    r := bucket_list.require_item_access(h, wish, CASE WHEN plan THEN 'edit'
        ELSE 'read' END);
    IF r.kind <> 'wish' OR NOT EXISTS (
        SELECT FROM bucket_list.items WHERE id = wish AND NOT is_archived)
    THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF r.version IS DISTINCT FROM (q->>'wishVersion')::BIGINT THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    IF NOT another AND EXISTS (
        SELECT FROM bucket_list.goal_wishes gw
        WHERE gw.wish_id = wish AND app_internal.can_read_resource(h, gw.goal_id))
    THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;

    INSERT INTO bucket_list.goal_wishes(goal_id, wish_id) VALUES (target, wish);
    IF plan THEN
        UPDATE bucket_list.items SET status = 'planned', updated_at = clock_timestamp()
        WHERE id = wish AND status IN ('wishlisted', 'considering', 'planned');
        IF NOT FOUND THEN
            RAISE EXCEPTION 'invalid transition' USING ERRCODE = '22023';
        END IF;
        UPDATE account_platform.resources SET version = version+1 WHERE id = wish;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (wish, actor, 'planned', jsonb_build_object('status', 'planned'));
    END IF;
END
$$;

CREATE FUNCTION bucket_list.board_pin(h TEXT, p bucket_list.pins)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    src JSONB;
BEGIN
    IF NOT app_internal.can_read_resource(h, p.item_id) THEN
        RETURN NULL;
    END IF;
    IF p.kind <> 'media' OR EXISTS (SELECT FROM media_library.media_usage_links u
        WHERE u.id = p.usage_id AND u.media_id = p.source_id AND u.placement_id = p.id
        AND u.consumer_resource_id = p.item_id AND u.consumer_module = 'M06'
        AND u.revoked_at IS NULL)
    THEN
        src := bucket_list.board_source(h, p.kind, p.source_id);
    END IF;
    IF src IS NULL THEN
        IF p.creator <> app_internal.session_actor(h) THEN
            RETURN NULL;
        END IF;
        RETURN jsonb_build_object('id', p.id, 'revision', p.revision, 'unavailable', TRUE,
            'evidence', p.evidence_for);
    END IF;
    RETURN src || jsonb_build_object('id', p.id, 'kind', p.kind, 'revision', p.revision,
        'description', p.description, 'url', p.url, 'cover', p.cover, 'evidence', p.evidence_for);
END
$$;

CREATE FUNCTION bucket_list.board_source(h TEXT, k TEXT, src UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    title_value TEXT;
    mime TEXT;
BEGIN
    IF k IN ('note', 'url') THEN
        RETURN '{}'::JSONB;
    END IF;
    IF k = 'capsule' THEN
        SELECT c.title INTO title_value FROM app_internal.available_time_capsules(h, src) a
        JOIN special_moments.time_capsules c ON c.id = a.id WHERE a.opened;
    ELSIF NOT app_internal.can_read_resource(h, src) THEN
        RETURN NULL;
    ELSIF k = 'surprise' THEN
        SELECT s.title INTO title_value FROM special_moments.secret_surprises s
        WHERE s.id = src AND s.state = 'revealed' AND s.revealed_at IS NOT NULL
            AND s.reveal_at <= statement_timestamp();
    ELSIF k = 'media' THEN
        SELECT COALESCE(NULLIF(m.title, ''), 'Tư liệu'), m.mime_type INTO title_value, mime
        FROM media_library.media m WHERE m.id = src;
    ELSIF k = 'diary' THEN
        SELECT COALESCE(NULLIF(d->>'title', ''), 'Nhật ký') INTO title_value
        FROM app_internal.browse_diary(h, jsonb_build_object('entryId', src, 'status', 'active')) d
        WHERE d->>'id' = src::TEXT;
    ELSIF k = 'book' THEN
        SELECT b.title INTO title_value FROM app_internal.read_photobook(h, src) b
        WHERE b.status NOT IN ('archived', 'trashed');
    ELSIF k = 'trip' THEN
        SELECT title INTO title_value FROM travel_planner.trips WHERE id = src;
    ELSIF k = 'place' THEN
        SELECT name INTO title_value FROM food_places.places WHERE id = src;
    ELSIF k = 'visit' THEN
        SELECT 'Lần ghé ' || visited_on::TEXT INTO title_value FROM food_places.visits
        WHERE id = src AND app_internal.can_read_resource(h, place_id);
    END IF;
    IF title_value IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN jsonb_strip_nulls(jsonb_build_object('source', src, 'title', title_value, 'mime', mime));
END
$$;

CREATE FUNCTION bucket_list.change_board(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    item_key UUID := (q->>'id')::UUID;
    r account_platform.resources;
    p bucket_list.pins;
    other bucket_list.pins;
    evidence UUID := (q->>'evidence')::UUID;
    k TEXT := q->>'kind';
    src UUID := (q->>'source')::UUID;
    descr TEXT := btrim(COALESCE(q->>'description', ''));
    location TEXT := NULLIF(btrim(q->>'url'), '');
    projection JSONB;
BEGIN
    r := bucket_list.require_item_access(h, item_key, 'edit');
    IF r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT FROM bucket_list.items WHERE id = item_key AND is_archived)
        OR (evidence IS NOT NULL AND NOT EXISTS (SELECT FROM bucket_list.achievements
        WHERE id = evidence AND (goal_id = item_key OR wish_id = item_key)))
    THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF op = 'pin.add' THEN
        IF k IS NULL OR (k NOT IN ('note', 'url') AND src IS NULL)
            OR bucket_list.board_source(h, k, src) IS NULL
        THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        p.id := gen_random_uuid();
        IF k = 'media' THEN
            p.usage_id := app_internal.register_media_usage_link(h, gen_random_uuid(), src, NULL,
                'M06', item_key, p.id, 'inspiration', TRUE);
        END IF;
        SELECT COALESCE(max(position), 0)+1 INTO p.position FROM bucket_list.pins
            WHERE item_id = item_key;
        INSERT INTO bucket_list.pins(id, item_id, evidence_for, creator, kind, source_id, usage_id,
            description, url, position)
        VALUES (p.id, item_key, evidence, actor, k, src, p.usage_id, descr, location, p.position);
        RETURN item_key;
    END IF;

    SELECT * INTO p FROM bucket_list.pins WHERE item_id = item_key
        AND id = (q->>'pin')::UUID FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    projection := bucket_list.board_pin(h, p);
    IF projection IS NULL OR (projection ? 'unavailable' AND op <> 'pin.remove') THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF p.revision IS DISTINCT FROM (q->>'revision')::BIGINT THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    IF op = 'pin.remove' THEN
        PERFORM bucket_list.unlink_pin(h, p);
        DELETE FROM bucket_list.pins WHERE id = p.id;
    ELSIF op = 'pin.edit' THEN
        UPDATE bucket_list.pins SET description = descr, url = location, revision = revision+1
            WHERE id = p.id;
    ELSIF op = 'pin.cover' AND r.owner_id = actor AND p.kind = 'media'
        AND p.evidence_for IS NULL
        AND projection->>'mime' LIKE 'image/%' THEN
        UPDATE bucket_list.pins SET cover = FALSE, revision = revision+1
            WHERE item_id = item_key AND cover AND id <> p.id;
        UPDATE bucket_list.pins SET cover = NOT cover, revision = revision+1
            WHERE id = p.id;
    ELSIF op = 'pin.move' THEN
        SELECT * INTO other FROM bucket_list.pins WHERE item_id = item_key
            AND id = (q->>'other')::UUID
            AND id <> p.id AND evidence_for IS NOT DISTINCT FROM p.evidence_for FOR UPDATE;
        IF NOT FOUND OR bucket_list.board_pin(h, other) IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF other.revision IS DISTINCT FROM (q->>'otherRevision')::BIGINT THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        UPDATE bucket_list.pins SET position = CASE WHEN id = p.id THEN other.position
            ELSE p.position END,
            revision = revision+1 WHERE id IN (p.id, other.id);
    ELSE
        RAISE EXCEPTION 'invalid pin' USING ERRCODE = '22023';
    END IF;
    RETURN item_key;
EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION 'pin conflict' USING ERRCODE = '40001';
    END
$$;

CREATE FUNCTION bucket_list.change_wish_or_collection(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := (q->>'id')::UUID;
    op TEXT := q->>'op';
    kind_name TEXT := q->>'kind';
    rev BIGINT := (q->>'version')::BIGINT;
    r account_platform.resources;
    opt record;
    next_status TEXT;
BEGIN
    IF op = 'create' THEN
        IF kind_name IS NULL OR kind_name NOT IN ('wish', 'collection') THEN
            RAISE EXCEPTION 'invalid kind' USING ERRCODE = '22023';
        END IF;
        target := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (target, 'M06', kind_name, actor);
        INSERT INTO bucket_list.items(id, title) VALUES (target, btrim(q->>'title'));
    ELSIF op = 'restore' THEN
        UPDATE account_platform.resources SET deleted_at = NULL
        WHERE id = target AND module = 'M06' AND owner_id = actor AND version = rev
            AND deleted_at IS NOT NULL AND EXISTS (SELECT FROM bucket_list.items
            WHERE id = target);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    ELSE
        r := bucket_list.require_item_access(h, target, CASE
            WHEN op IN ('add', 'remove', 'swap', 'edit') THEN 'edit'
            WHEN op = 'revoke' THEN 'revoke' ELSE 'owner' END);
        IF NOT EXISTS (SELECT FROM bucket_list.items WHERE id = target) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        kind_name := r.kind;
        IF op IS DISTINCT FROM 'add' AND r.version IS DISTINCT FROM rev THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        IF op IN ('add', 'remove', 'swap', 'edit') AND (SELECT is_archived
            FROM bucket_list.items WHERE id = target) THEN
            RAISE EXCEPTION 'inactive' USING ERRCODE = '42501';
        END IF;
        IF op IN ('add', 'remove', 'swap') AND r.kind = 'collection' THEN
            PERFORM bucket_list.change_members(h, target, q);
            RETURN target;
        ELSIF op = 'grant' THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
            WHERE role = q->>'role' AND space_id = (q->>'space')::UUID
                AND recipient_id = (q->>'recipient')::UUID;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target, opt.space_id,
                opt.recipient_id, opt.role, rev, TRUE);
        ELSIF op = 'revoke' THEN
            PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), target, (q->>'grant')::UUID,
                rev, TRUE);
        ELSIF op = 'trash' THEN
            UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
            WHERE resource_id = target AND revoked_at IS NULL;
            UPDATE account_platform.resources SET deleted_at = clock_timestamp()
                WHERE id = target;
        ELSIF op IN ('archive', 'unarchive', 'edit') THEN
            UPDATE account_platform.resources SET version = version+1
                WHERE id = target;
            UPDATE bucket_list.items SET is_archived = (op = 'archive')
                WHERE id = target;
        ELSE
            RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
        END IF;
    END IF;
    IF op IN ('edit', 'create') THEN
        next_status := CASE WHEN kind_name = 'wish' THEN COALESCE(q->>'status', 'wishlisted') END;
        UPDATE bucket_list.items SET title = btrim(q->>'title'), description = COALESCE(q->>
            'description', ''),
            category = btrim(COALESCE(q->>'category', '')), priority = COALESCE(q->>'priority', ''),
            tags = ARRAY(SELECT DISTINCT btrim(value) FROM jsonb_array_elements_text(q->'tags')
            WHERE btrim(value) <> ''),
            timeframe = COALESCE(q->>'timeframe', ''), status = next_status,
            fulfilled_date = CASE WHEN next_status = 'fulfilled' THEN NULLIF(q->>'fulfilledDate', '')::DATE
            END,
            fulfillment_note = CASE WHEN next_status = 'fulfilled' THEN COALESCE(q->>
            'fulfillmentNote', '') ELSE '' END
        WHERE id = target;
    END IF;
    UPDATE bucket_list.items SET updated_at = clock_timestamp() WHERE id = target;
    INSERT INTO bucket_list.history(item_id, actor_id, action, details)
    VALUES (target, actor, op, jsonb_strip_nulls(jsonb_build_object('status', next_status, 'role', q
        ->>'role')));
    RETURN target;
END
$$;

CREATE FUNCTION bucket_list.change_without_pins(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    goal_key UUID := (q->>'id')::UUID;
    milestone_key UUID;
    r account_platform.resources;
    due DATE;
    event UUID;
BEGIN
    IF op IN ('milestone.edit', 'calendar.add', 'calendar.unlink', 'calendar.retry') THEN
        milestone_key := (q->>'milestone')::UUID;
    END IF;
    IF op NOT LIKE 'calendar.%' THEN
        IF op IN ('goal.edit', 'goal.reopen', 'milestone.edit') THEN
            r := bucket_list.require_item_access(h, goal_key, 'edit', (q->>'version')::BIGINT);
            due := bucket_list.calendar_date(goal_key, milestone_key);
        END IF;
        goal_key := bucket_list.change_without_calendar(h, actor, q);
        IF op IN ('goal.edit', 'goal.reopen', 'milestone.edit')
            AND due IS DISTINCT FROM bucket_list.calendar_date(goal_key, milestone_key)
            AND EXISTS (SELECT FROM bucket_list.calendar_links WHERE goal_id = goal_key
            AND slot = COALESCE(milestone_key, goal_key))
        THEN
            PERFORM bucket_list.push_calendar_date(h, goal_key, milestone_key, NULL);
        END IF;
        RETURN goal_key;
    END IF;

    r := bucket_list.require_item_access(h, goal_key, 'owner');
    IF r.kind <> 'goal' OR EXISTS (SELECT FROM bucket_list.items WHERE id = goal_key
        AND is_archived)
        OR (milestone_key IS NOT NULL AND NOT EXISTS (SELECT FROM bucket_list.milestones
        WHERE id = milestone_key AND goal_id = goal_key))
    THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    due := bucket_list.calendar_date(goal_key, milestone_key);
    IF op = 'calendar.add' AND due IS NOT NULL THEN
        IF EXISTS (SELECT FROM bucket_list.calendar_links WHERE goal_id = goal_key
            AND slot = COALESCE(milestone_key, goal_key))
        THEN
            RAISE EXCEPTION 'calendar conflict: already linked' USING ERRCODE = '40001';
        END IF;
        event := app_internal.register_calendar_event(h, gen_random_uuid(),
            CASE WHEN milestone_key IS NULL THEN 'Hạn mục tiêu' ELSE 'Mốc mục tiêu' END,
            'personal', NULL, 'confirmed', TRUE, due, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
        INSERT INTO bucket_list.calendar_links(goal_id, milestone_id, event_id, event_version)
        VALUES (goal_key, milestone_key, event, 1);
    ELSIF op = 'calendar.unlink' THEN
        DELETE FROM bucket_list.calendar_links WHERE goal_id = goal_key
            AND slot = COALESCE(milestone_key, goal_key);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'invalid link' USING ERRCODE = '22023';
        END IF;
    ELSIF op = 'calendar.retry' AND due IS NOT NULL AND q->>'eventVersion' IS NOT NULL THEN
        PERFORM bucket_list.push_calendar_date(h, goal_key, milestone_key, (q->>'eventVersion')::BIGINT);
        IF EXISTS (SELECT FROM bucket_list.calendar_links WHERE goal_id = goal_key
            AND slot = COALESCE(milestone_key, goal_key) AND pending)
        THEN
            RAISE EXCEPTION 'calendar conflict' USING ERRCODE = '40001';
        END IF;
    ELSE
        RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
    END IF;
    UPDATE account_platform.resources SET version = version+1 WHERE id = goal_key;
    UPDATE bucket_list.items SET updated_at = clock_timestamp() WHERE id = goal_key;
    INSERT INTO bucket_list.history(item_id, actor_id, action, details)
    VALUES (goal_key, actor, op, jsonb_build_object('milestone', milestone_key));
    RETURN goal_key;
END
$$;

CREATE FUNCTION bucket_list.unlink_pin(h TEXT, p bucket_list.pins)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p.kind = 'media' AND EXISTS (SELECT FROM media_library.media_usage_links
        WHERE id = p.usage_id AND revoked_at IS NULL) THEN
        PERFORM app_internal.revoke_media_usage_link_by_consumer(h, gen_random_uuid(),
            p.usage_id, 'M06', p.item_id, p.id, TRUE);
    END IF;
END
$$;

CREATE FUNCTION bucket_list.board(h TEXT, target UUID)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH visible AS MATERIALIZED (
        SELECT p.position, p.id, bucket_list.board_pin(h, p) v
        FROM bucket_list.pins p WHERE p.item_id = target
    )
    SELECT COALESCE(jsonb_agg(v ORDER BY position, id) FILTER(WHERE v IS NOT NULL), '[]')
        FROM visible
$$;

CREATE FUNCTION bucket_list.board_options(h TEXT, k TEXT)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH candidates AS (
        SELECT id FROM photobooks.diary_entries WHERE k = 'diary'
        UNION ALL SELECT id FROM photobooks.photobooks WHERE k = 'book'
        UNION ALL SELECT id FROM food_places.places WHERE k = 'place'
        UNION ALL SELECT id FROM food_places.visits WHERE k = 'visit'
        UNION ALL SELECT id FROM travel_planner.trips WHERE k = 'trip'
        UNION ALL SELECT id FROM special_moments.secret_surprises WHERE k = 'surprise'
        AND state = 'revealed'
    ), readable AS MATERIALIZED (
        SELECT id FROM candidates WHERE app_internal.can_read_resource(h, id)
        UNION ALL SELECT id FROM app_internal.available_time_capsules(h)
        WHERE k = 'capsule' AND opened
    ), choices AS MATERIALIZED (
        SELECT bucket_list.board_source(h, k, id) v FROM readable
    )
    SELECT COALESCE(jsonb_agg(v ORDER BY v->>'title', v->>'source') FILTER(
        WHERE v IS NOT NULL), '[]')
    FROM choices
$$;
