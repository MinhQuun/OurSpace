-- Bucket List / Items

CREATE FUNCTION bucket_list.calendar_date(goal_key UUID, milestone_key UUID)
RETURNS DATE
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE WHEN milestone_key IS NULL THEN (SELECT deadline_date
        FROM bucket_list.goals WHERE id = goal_key)
    ELSE (SELECT due_date FROM bucket_list.milestones WHERE id = milestone_key
        AND goal_id = goal_key) END
$$;

CREATE FUNCTION bucket_list.change_item(h TEXT, actor UUID, q JSONB)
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
            AND ti.owner_id = actor AND ti.state = 'trashed'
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
            AND ti.owner_id = actor AND ti.state = 'trashed'
            AND r.deleted_at IS NOT NULL AND r.version = rev
        ORDER BY ti.trashed_at DESC
        LIMIT 1;
        IF trash_id IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE account_platform.trashed_items SET state = 'purged'
            WHERE id = trash_id;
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

CREATE FUNCTION bucket_list.change_without_calendar(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
BEGIN
    IF op = 'revoke' OR op = 'trash' THEN
        -- Do not count signatures obtained before the partner lost access.
        PERFORM 1 FROM account_platform.resources WHERE id = (q->>'id')::UUID
            AND module = 'M06' AND kind = 'goal' AND owner_id = actor FOR UPDATE;
        IF FOUND THEN
            UPDATE bucket_list.goals g SET definition = g.definition+1
            WHERE g.id = (q->>'id')::UUID AND g.state <> 'completed'
                AND EXISTS (SELECT FROM bucket_list.goal_confirmations c
                WHERE c.goal_id = g.id AND c.definition = g.definition);
        END IF;
    END IF;
    IF op = 'grant' AND q->>'role' = 'contributor' THEN
        IF NOT EXISTS (SELECT FROM bucket_list.goals WHERE id = (q->>'id')::UUID)
        THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        PERFORM bucket_list.change_wish_or_collection(h, actor, q || '{"role":"viewer"}'::JSONB);
        INSERT INTO bucket_list.contributor_scopes(grant_id)
        SELECT id FROM account_platform.resource_grants
        WHERE resource_id = (q->>'id')::UUID AND grantee_id = (q->>'recipient')::UUID
            AND space_id = (q->>'space')::UUID AND role = 'viewer'
            AND revoked_at IS NULL;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN (q->>'id')::UUID;
    END IF;
    IF op LIKE 'goal.%' THEN
        RETURN bucket_list.change_goal(h, actor, q);
    END IF;
    IF op LIKE 'milestone.%' OR op LIKE 'task.%' THEN
        RETURN bucket_list.change_goal_work(h, actor, q);
    END IF;
    IF op LIKE 'achievement.%' THEN
        RETURN bucket_list.change_achievement(h, actor, q);
    END IF;
    IF op = 'edit' AND EXISTS (
        SELECT FROM bucket_list.goals WHERE id = (q->>'id')::UUID)
    THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN bucket_list.change_wish_or_collection(h, actor, q);
END
$$;

CREATE FUNCTION bucket_list.change_without_recovery(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    p bucket_list.pins;
    item_key UUID := (q->>'id')::UUID;
BEGIN
    IF q->>'op' LIKE 'pin.%' THEN
        RETURN bucket_list.change_board(h, actor, q);
    END IF;
    IF q->>'op' = 'achievement.delete' THEN
        PERFORM bucket_list.require_item_access(h, item_key, 'edit');
        FOR p IN SELECT * FROM bucket_list.pins WHERE item_id = item_key
            AND evidence_for = (q->>'achievement')::UUID LOOP
            PERFORM bucket_list.unlink_pin(h, p);
        END LOOP;
    END IF;
    RETURN bucket_list.change_without_pins(h, actor, q);
END
$$;

CREATE FUNCTION bucket_list.has_linked_module(h TEXT, item_key UUID, mod TEXT)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE mod
    WHEN 'M01' THEN EXISTS (
        SELECT 1 FROM bucket_list.pins p
        WHERE p.item_id = item_key AND p.kind IN ('diary', 'book')
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    )
    WHEN 'M02' THEN EXISTS (
        SELECT 1 FROM bucket_list.pins p
        WHERE p.item_id = item_key AND p.kind = 'media'
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    )
    WHEN 'M03' THEN EXISTS (
        SELECT 1 FROM bucket_list.pins p
        WHERE p.item_id = item_key AND p.kind IN ('place', 'visit')
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    ) OR EXISTS (
        SELECT 1 FROM bucket_list.goals g
        JOIN bucket_list.goal_sources gs ON gs.goal_id = g.id
        WHERE g.id = item_key AND g.method = 'linked' AND g.metric IN ('places', 'visits')
        AND app_internal.can_read_resource(h, gs.source_id)
    )
    WHEN 'M04' THEN EXISTS (
        SELECT 1 FROM bucket_list.pins p
        WHERE p.item_id = item_key AND p.kind = 'trip'
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    ) OR EXISTS (
        SELECT 1 FROM bucket_list.goals g
        JOIN bucket_list.goal_sources gs ON gs.goal_id = g.id
        WHERE g.id = item_key AND g.method = 'linked' AND g.metric = 'trip'
        AND app_internal.can_read_resource(h, gs.source_id)
    )
    WHEN 'M05' THEN EXISTS (
        SELECT 1 FROM bucket_list.calendar_links c
        WHERE c.goal_id = item_key AND app_internal.can_read_resource(h, c.event_id)
    )
    WHEN 'M08' THEN EXISTS (
        SELECT 1 FROM bucket_list.pins p
        WHERE p.item_id = item_key AND p.kind IN ('surprise', 'capsule')
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    )
    ELSE FALSE
    END
$$;

CREATE FUNCTION bucket_list.insights(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    scope_filter TEXT := COALESCE(NULLIF(q ->> 'scope', ''), 'all');
    category_filter TEXT := lower(btrim(COALESCE(q ->> 'category', '')));
    year_filter INTEGER := NULLIF(q ->> 'year', '')::INTEGER;
    today_date DATE := COALESCE(NULLIF(q ->> 'today', '')::DATE, CURRENT_DATE);
    result JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    WITH base AS MATERIALIZED (
        SELECT i.*, r.kind, r.owner_id, bucket_list.item_is_shared(i.id) AS is_shared
        FROM bucket_list.items i
        JOIN account_platform.resources r ON r.id = i.id
        WHERE r.module = 'M06' AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(h, i.id)
        AND (scope_filter = 'all'
        OR (scope_filter = 'shared' AND bucket_list.item_is_shared(i.id))
        OR (scope_filter = 'personal' AND NOT bucket_list.item_is_shared(i.id)))
        AND (category_filter = '' OR lower(btrim(i.category)) = category_filter)
    ), scoped_active AS MATERIALIZED (
        SELECT b.* FROM base b
        LEFT JOIN bucket_list.goals g ON g.id = b.id
        WHERE NOT b.is_archived AND (
        year_filter IS NULL
        OR (g.id IS NOT NULL AND g.deadline_date IS NOT NULL AND extract(year
        FROM g.deadline_date)::INT = year_filter)
        OR (b.fulfilled_date IS NOT NULL AND extract(year FROM b.fulfilled_date)::INT = year_filter)
        OR EXISTS (
        SELECT 1 FROM bucket_list.achievements a
        WHERE (a.goal_id = b.id OR a.wish_id = b.id)
        AND extract(year FROM a.achieved_on)::INT = year_filter
    )
        OR (
        (g.id IS NULL OR g.deadline_date IS NULL)
        AND b.fulfilled_date IS NULL
        AND extract(year FROM b.updated_at)::INT = year_filter
    )
    )
    ), active_goals AS MATERIALIZED (
        SELECT g.* FROM scoped_active s JOIN bucket_list.goals g ON g.id = s.id
    )
    SELECT jsonb_build_object(
        'scope', scope_filter,
        'wishesTotal', (SELECT count(*)::INT FROM scoped_active WHERE kind = 'wish'),
        'wishesFulfilled', (SELECT count(*)::INT FROM scoped_active
        WHERE kind = 'wish' AND status = 'fulfilled'),
        'goalsDraft', (SELECT count(*)::INT FROM active_goals WHERE state = 'draft'),
        'goalsActive', (SELECT count(*)::INT FROM active_goals WHERE state = 'active'),
        'goalsPaused', (SELECT count(*)::INT FROM active_goals WHERE state = 'paused'),
        'goalsCompleted', (SELECT count(*)::INT FROM active_goals WHERE state = 'completed'),
        'goalsCancelled', (SELECT count(*)::INT FROM active_goals WHERE state = 'cancelled'),
        'goalsOverdue', (
        SELECT count(*)::INT FROM active_goals
        WHERE state = 'active' AND deadline_date IS NOT NULL AND deadline_date < today_date
    ),
        'milestonesUpcoming', (
        SELECT count(*)::INT FROM bucket_list.milestones m
        JOIN active_goals g ON g.id = m.goal_id
        WHERE g.state = 'active' AND m.status NOT IN ('completed', 'skipped', 'cancelled')
        AND m.due_date IS NOT NULL AND m.due_date >= today_date
    ),
        'achievementsTotal', (
        SELECT count(*)::INT FROM bucket_list.achievements a
        WHERE (year_filter IS NULL OR extract(year FROM a.achieved_on)::INT = year_filter)
        AND (
        EXISTS (SELECT 1 FROM base b WHERE b.id = a.goal_id)
        OR EXISTS (SELECT 1 FROM base b WHERE b.id = a.wish_id)
    )
    ),
        'archivedTotal', (SELECT count(*)::INT FROM base WHERE is_archived),
        'missingMetricGoals', (
        SELECT count(*)::INT FROM active_goals g
        WHERE g.state = 'active' AND (
        (g.method = 'numeric' AND g.current_value IS NULL)
        OR (g.method = 'checklist' AND COALESCE((bucket_list.goal_checklist(g) ->> 'eligible')::INT,
        0) = 0)
        OR (g.method = 'linked' AND COALESCE((bucket_list.linked_progress(h, g) ? 'unavailable'),
        TRUE))
    )
    ),
        'categories', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('name', name, 'count', cnt)
        ORDER BY cnt DESC, lower(name))
        FROM (
        SELECT btrim(category) AS name, count(*)::INT AS cnt
        FROM scoped_active WHERE btrim(category) <> ''
        GROUP BY btrim(category)
    ) c
    ), '[]'::JSONB)
    ) INTO result;
    RETURN result;
EXCEPTION
    WHEN data_exception THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION bucket_list.item_matches_search(
    h TEXT,
    actor UUID,
    i bucket_list.items,
    r account_platform.resources,
    q JSONB
)
RETURNS BOOLEAN
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    section_filter TEXT := COALESCE(NULLIF(q ->> 'section', ''), 'active');
    query_text TEXT := lower(btrim(COALESCE(q ->> 'query', '')));
    kind_filter TEXT := NULLIF(q ->> 'kind', '');
    scope_filter TEXT := NULLIF(q ->> 'scope', '');
    state_filter TEXT := NULLIF(q ->> 'state', '');
    owner_filter TEXT := NULLIF(q ->> 'owner', '');
    category_filter TEXT := lower(btrim(COALESCE(q ->> 'category', '')));
    year_filter INTEGER := NULLIF(q ->> 'year', '')::INTEGER;
    module_filter TEXT := NULLIF(q ->> 'linkedModule', '');
    progress_filter TEXT := NULLIF(q ->> 'progress', '');
    today_date DATE := COALESCE(NULLIF(q ->> 'today', '')::DATE, CURRENT_DATE);
    g bucket_list.goals;
    has_goal BOOLEAN := FALSE;
    shared BOOLEAN := FALSE;
    haystack TEXT;
    word TEXT;
    chk JSONB;
    lnk JSONB;
    eligible INTEGER;
    done_count INTEGER;
    ready BOOLEAN;
BEGIN
    IF section_filter = 'trash' THEN
        IF r.deleted_at IS NULL OR r.owner_id <> actor THEN
            RETURN FALSE;
        END IF;
    ELSIF section_filter = 'archive' THEN
        IF r.deleted_at IS NOT NULL OR NOT i.is_archived OR NOT app_internal.can_read_resource(h, i.id)
            THEN
            RETURN FALSE;
        END IF;
    ELSE
        IF r.deleted_at IS NOT NULL OR i.is_archived OR NOT app_internal.can_read_resource(h, i.id)
            THEN
            RETURN FALSE;
        END IF;
    END IF;

    IF kind_filter IS NOT NULL AND r.kind <> kind_filter THEN
        RETURN FALSE;
    END IF;
    IF owner_filter = 'me' AND r.owner_id <> actor THEN
        RETURN FALSE;
    END IF;
    IF owner_filter = 'other' AND r.owner_id = actor THEN
        RETURN FALSE;
    END IF;
    IF r.deleted_at IS NULL THEN
        shared := bucket_list.item_is_shared(i.id);
    END IF;
    IF scope_filter = 'shared' AND NOT shared THEN
        RETURN FALSE;
    END IF;
    IF scope_filter = 'private' AND shared THEN
        RETURN FALSE;
    END IF;
    IF category_filter <> '' AND lower(btrim(i.category)) <> category_filter THEN
        RETURN FALSE;
    END IF;

    IF r.kind = 'goal' THEN
        SELECT * INTO g FROM bucket_list.goals WHERE id = i.id;
        has_goal := FOUND;
    END IF;

    IF state_filter IS NOT NULL THEN
        IF state_filter = 'overdue' THEN
            IF NOT has_goal OR g.state <> 'active' OR g.deadline_date IS NULL
                OR g.deadline_date >= today_date THEN
                RETURN FALSE;
            END IF;
        ELSIF COALESCE(CASE WHEN has_goal THEN g.state ELSE i.status END, '') <> state_filter THEN
            RETURN FALSE;
        END IF;
    END IF;

    IF year_filter IS NOT NULL THEN
        IF NOT (
            (has_goal AND g.deadline_date IS NOT NULL AND extract(year
            FROM g.deadline_date)::INT = year_filter)
            OR (i.fulfilled_date IS NOT NULL AND extract(year FROM i.fulfilled_date)::INT =
            year_filter)
            OR EXISTS (
            SELECT 1 FROM bucket_list.achievements a
            WHERE (a.goal_id = i.id OR a.wish_id = i.id)
            AND extract(year FROM a.achieved_on)::INT = year_filter
        )
            OR (
            (NOT has_goal OR g.deadline_date IS NULL)
            AND i.fulfilled_date IS NULL
            AND extract(year FROM i.updated_at)::INT = year_filter
        )
        ) THEN
            RETURN FALSE;
        END IF;
    END IF;

    IF module_filter IS NOT NULL THEN
        IF r.deleted_at IS NOT NULL OR NOT bucket_list.has_linked_module(h, i.id, module_filter)
            THEN
            RETURN FALSE;
        END IF;
    END IF;

    IF progress_filter IS NOT NULL THEN
        IF NOT has_goal THEN
            RETURN FALSE;
        END IF;
        IF progress_filter = 'completed' THEN
            IF g.state <> 'completed' THEN
                RETURN FALSE;
            END IF;
        ELSIF progress_filter = 'ready' THEN
            IF g.state <> 'active' OR NOT bucket_list.goal_ready(h, g) THEN
                RETURN FALSE;
            END IF;
        ELSIF progress_filter = 'not_started' THEN
            IF g.state = 'completed' THEN
                RETURN FALSE;
            END IF;
            IF g.method = 'numeric' THEN
                IF g.current_value IS NOT NULL AND g.current_value > 0 THEN
                    RETURN FALSE;
                END IF;
            ELSIF g.method = 'checklist' THEN
                chk := bucket_list.goal_checklist(g);
                done_count := COALESCE((chk ->> 'done')::INT, 0);
                IF done_count > 0 THEN
                    RETURN FALSE;
                END IF;
            ELSIF g.method = 'outcome' THEN
                IF g.outcome_met THEN
                    RETURN FALSE;
                END IF;
            ELSIF g.method = 'linked' THEN
                lnk := bucket_list.linked_progress(h, g);
                IF lnk IS NULL OR (lnk ? 'unavailable') OR COALESCE((lnk ->> 'value')::NUMERIC, 0) >
                    0 THEN
                    RETURN FALSE;
                END IF;
            END IF;
        ELSIF progress_filter = 'in_progress' THEN
            IF g.state = 'completed' THEN
                RETURN FALSE;
            END IF;
            ready := bucket_list.goal_ready(h, g);
            IF ready THEN
                RETURN FALSE;
            END IF;
            IF g.method = 'numeric' THEN
                IF g.current_value IS NULL OR g.current_value <= 0 THEN
                    RETURN FALSE;
                END IF;
            ELSIF g.method = 'checklist' THEN
                chk := bucket_list.goal_checklist(g);
                eligible := COALESCE((chk ->> 'eligible')::INT, 0);
                done_count := COALESCE((chk ->> 'done')::INT, 0);
                IF eligible = 0 OR done_count <= 0 THEN
                    RETURN FALSE;
                END IF;
            ELSIF g.method = 'outcome' THEN
                IF g.outcome_met THEN
                    RETURN FALSE;
                END IF;
                IF NOT EXISTS (
                    SELECT 1 FROM bucket_list.tasks t WHERE t.goal_id = g.id
                    AND t.status IN ('in_progress', 'done')
                ) THEN
                    RETURN FALSE;
                END IF;
            ELSIF g.method = 'linked' THEN
                lnk := bucket_list.linked_progress(h, g);
                IF lnk IS NULL OR (lnk ? 'unavailable') OR COALESCE((lnk ->> 'value')::NUMERIC, 0)
                    <= 0 THEN
                    RETURN FALSE;
                END IF;
            END IF;
        END IF;
    END IF;

    IF query_text <> '' THEN
        haystack := lower(concat_ws(
            ' ',
            i.title,
            i.description,
            i.category,
            array_to_string(i.tags, ' '),
            i.priority,
            i.timeframe,
            (SELECT string_agg(m.title || ' ' || m.criteria, ' ') FROM bucket_list.milestones m
            WHERE m.goal_id = i.id),
            (SELECT string_agg(t.title || ' ' || t.description || ' ' || t.notes, ' ')
            FROM bucket_list.tasks t WHERE t.goal_id = i.id),
            (SELECT string_agg(a.title || ' ' || a.note, ' ') FROM bucket_list.achievements a
            WHERE a.goal_id = i.id OR a.wish_id = i.id)
        ));
        FOR word IN SELECT part FROM regexp_split_to_table(query_text, '\s+') part
            WHERE part <> '' LOOP
            IF strpos(haystack, word) = 0 THEN
                RETURN FALSE;
            END IF;
        END LOOP;
    END IF;
    RETURN TRUE;
END
$$;

CREATE FUNCTION bucket_list.project_without_calendar(h TEXT, entry JSONB)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE
    WHEN NOT(entry ? 'deleted') AND entry->>'kind' = 'goal'
    THEN entry || jsonb_build_object(
        'actorId', app_internal.session_actor(h),
        'role', CASE WHEN bucket_list.contributor_grant(g.id, app_internal.session_actor(h))
        THEN 'contributor' ELSE entry->>'role' END,
        'grant', CASE WHEN bucket_list.contributor_grant(g.id, (entry#>>'{grant,recipientId}')::UUID)
        THEN (entry->'grant') || '{"role":"contributor"}'::JSONB ELSE entry->'grant' END,
        'goal', bucket_list.goal_view(h, g),
        'sourceIds', COALESCE((SELECT jsonb_agg(w.wish_id)
        FROM bucket_list.goal_wishes w
        WHERE w.goal_id = g.id AND app_internal.can_read_resource(h, w.wish_id)), '[]'::JSONB),
        'achievements', bucket_list.item_achievements(h, g.id))
    WHEN NOT(entry ? 'deleted') AND entry->>'kind' = 'wish'
    THEN entry || jsonb_build_object(
        'achievements', bucket_list.item_achievements(h, (entry->>'id')::UUID))
    ELSE entry END
    FROM (SELECT 1) seed
    LEFT JOIN bucket_list.goals g ON g.id = (entry->>'id')::UUID
$$;

CREATE FUNCTION bucket_list.push_calendar_date(
    h TEXT,
    goal_key UUID,
    milestone_key UUID,
    expected BIGINT
)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    link bucket_list.calendar_links;
    e couple_calendar.events;
    due DATE := bucket_list.calendar_date(goal_key, milestone_key);
    revision BIGINT;
BEGIN
    SELECT * INTO link FROM bucket_list.calendar_links
    WHERE goal_id = goal_key AND slot = COALESCE(milestone_key, goal_key) FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'invalid link' USING ERRCODE = '22023';
    END IF;
    UPDATE bucket_list.calendar_links SET pending = TRUE WHERE event_id = link.event_id;
    IF due IS NULL THEN
        RETURN;
    END IF;
BEGIN
    SELECT * INTO e FROM couple_calendar.events WHERE id = link.event_id FOR UPDATE;
    IF NOT FOUND OR e.owner_id <> app_internal.session_actor(h)
        OR NOT app_internal.can_read_resource(h, e.id)
        OR e.version <> COALESCE(expected, link.event_version)
        OR (link.pending AND expected IS NULL)
        OR NOT e.is_all_day OR e.end_date IS NOT NULL
        OR e.status NOT IN ('tentative', 'confirmed')
        OR EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id = e.id)
        OR EXISTS (SELECT FROM account_platform.resource_grants rg
        JOIN account_platform.couple_spaces s ON s.id = rg.space_id
        WHERE rg.resource_id = e.id AND rg.revoked_at IS NULL AND s.state <> 'active')
    THEN
        RETURN;
    END IF;
    revision := e.version;
    IF e.start_date <> due THEN
        revision := app_internal.edit_calendar_event(h, gen_random_uuid(), e.id, e.version,
            e.title, e.category, e.description, TRUE, due, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
            NULL, '{}'::JSONB);
    END IF;
    UPDATE bucket_list.calendar_links SET event_version = revision, pending = FALSE
        WHERE event_id = e.id;
EXCEPTION
    WHEN data_exception OR insufficient_privilege OR lock_not_available
        OR serialization_failure THEN
        RETURN;
    END;
END
$$;

CREATE FUNCTION bucket_list.read_items(h TEXT, q JSONB)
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
    WHERE r.module = 'M06' AND (target IS NULL OR i.id = target)
        AND ((r.deleted_at IS NULL AND app_internal.can_read_resource(h, i.id))
        OR (r.deleted_at IS NOT NULL AND r.owner_id = actor));
    IF target IS NOT NULL AND result IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN COALESCE(result, '[]');
END
$$;

CREATE FUNCTION bucket_list.search_items(h TEXT, q JSONB)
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
        WHERE r.module = 'M06' AND btrim(i.category) <> ''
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
        WHERE r.module = 'M06'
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

CREATE FUNCTION bucket_list.visible_refs(h TEXT, item_key UUID)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'wishes', COALESCE((
        SELECT jsonb_agg(gw.wish_id::TEXT ORDER BY gw.wish_id)
        FROM bucket_list.goal_wishes gw
        WHERE gw.goal_id = item_key AND app_internal.can_read_resource(h, gw.wish_id)
    ), '[]'::JSONB),
        'linked', COALESCE((
        SELECT jsonb_agg(gs.source_id::TEXT ORDER BY gs.source_id)
        FROM bucket_list.goal_sources gs
        WHERE gs.goal_id = item_key AND app_internal.can_read_resource(h, gs.source_id)
    ), '[]'::JSONB),
        'pins', COALESCE((
        SELECT jsonb_agg(p.source_id::TEXT ORDER BY p.source_id)
        FROM bucket_list.pins p
        WHERE p.item_id = item_key AND p.source_id IS NOT NULL
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    ), '[]'::JSONB),
        'calendar', COALESCE((
        SELECT jsonb_agg(c.event_id::TEXT ORDER BY c.event_id)
        FROM bucket_list.calendar_links c
        WHERE c.goal_id = item_key AND app_internal.can_read_resource(h, c.event_id)
    ), '[]'::JSONB)
    )
$$;

CREATE FUNCTION bucket_list.calendar_projection(h TEXT, goal_key UUID)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_object_agg(c.slot, CASE
        WHEN e.id IS NULL THEN jsonb_build_object('state', 'unavailable')
        ELSE jsonb_build_object('id', e.id, 'version', e.version, 'date', e.start_date,
        'state', CASE
        WHEN e.status IN ('completed', 'cancelled') OR NOT e.is_all_day
        OR e.end_date IS NOT NULL
        OR EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id = e.id) THEN 'locked'
        WHEN c.pending THEN 'pending'
        WHEN e.start_date IS DISTINCT FROM bucket_list.calendar_date(goal_key, c.milestone_id)
        THEN 'conflict'
        ELSE 'synced' END) END), '{}'::JSONB)
    FROM bucket_list.calendar_links c
    JOIN account_platform.resources r ON r.id = c.goal_id
    LEFT JOIN couple_calendar.events e ON e.id = c.event_id AND app_internal.can_read_resource(h, e.id)
    WHERE c.goal_id = goal_key AND app_internal.can_read_resource(h, goal_key)
        AND (e.id IS NOT NULL OR r.owner_id = app_internal.session_actor(h))
$$;

CREATE FUNCTION bucket_list.project_without_pins(h TEXT, entry JSONB)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT bucket_list.project_without_calendar(h, entry) || CASE
    WHEN entry->>'kind' = 'goal' AND NOT(entry ? 'deleted')
    THEN jsonb_build_object('calendar', bucket_list.calendar_projection(h, (entry->>'id')::UUID))
    ELSE '{}'::JSONB END
$$;

CREATE FUNCTION bucket_list.project_without_recovery(h TEXT, entry JSONB)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT bucket_list.project_without_pins(h, entry) || CASE WHEN entry ? 'deleted'
    THEN '{}'::JSONB ELSE jsonb_build_object('pins', bucket_list.board(h, (entry->>'id')::UUID)) END
$$;

CREATE FUNCTION bucket_list.project_item(h TEXT, entry JSONB)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT bucket_list.project_without_recovery(h, entry) || CASE
    WHEN entry ? 'deleted' THEN COALESCE((
        SELECT jsonb_build_object('trashId', ti.id, 'canPurge',
        GREATEST(ti.expires_at, ti.trashed_at + INTERVAL '720 hours') <= statement_timestamp())
        FROM account_platform.trashed_items ti
        WHERE ti.source_id = (entry ->> 'id')::UUID AND ti.source_module = 'M06'
        AND ti.owner_id = app_internal.session_actor(h) AND ti.state = 'trashed'
        ORDER BY ti.trashed_at DESC LIMIT 1
    ), '{}'::JSONB)
    WHEN entry ->> 'role' = 'owner' THEN jsonb_build_object(
        'missingAfterRestore', bucket_list.has_missing_after_restore(h, (entry ->> 'id')::UUID)
    )
    ELSE '{}'::JSONB
    END
$$;
