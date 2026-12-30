-- Food Places / Plans

CREATE FUNCTION food_places.cancel_linked_event(h TEXT, cmd UUID, p_event UUID)
RETURNS TEXT
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    e couple_calendar.events%ROWTYPE;
    er account_platform.resources%ROWTYPE;
    inner_cmd UUID;
BEGIN
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event FOR UPDATE;
    SELECT * INTO er FROM account_platform.resources WHERE id = p_event FOR UPDATE;
    IF e.id IS NULL OR er.id IS NULL OR er.deleted_at IS NOT NULL THEN
        RETURN 'unavailable';
    END IF;
    IF NOT app_internal.can_read_resource(h, p_event) THEN
        RETURN 'unavailable';
    END IF;
    IF e.status = 'cancelled' THEN
        RETURN 'already_cancelled';
    END IF;
    IF e.status = 'completed' THEN
        RETURN 'not_active';
    END IF;
    IF NOT app_internal.can_manage_calendar_event(h, p_event) THEN
        RETURN 'denied';
    END IF;
    inner_cmd := md5(cmd::TEXT || ':cancel-event')::UUID;
BEGIN
    PERFORM app_internal.cancel_calendar_event(h, inner_cmd, p_event, e.version, 'event', TRUE);
    RETURN 'cancelled';
EXCEPTION
    WHEN OTHERS THEN
        IF SQLSTATE NOT IN ('42501', '40001', '22023') THEN
            RAISE;
        END IF;
        RETURN CASE SQLSTATE WHEN '42501' THEN 'denied'
        WHEN '40001' THEN 'conflict' ELSE 'unavailable' END;
    END;
END
$$;

CREATE FUNCTION food_places.change_plan(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    target UUID := (q->>'id')::UUID;
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    opt record;
BEGIN
    IF op = 'plan' THEN
        RETURN food_places.save_plan(h, actor, q);
    END IF;
    IF op IN ('plan.grant', 'plan.revoke') THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        PERFORM food_places.require_access(h, target, 'date_plan',
            CASE WHEN op = 'plan.grant' THEN 'owner' ELSE 'revoke' END, rev);
        IF op = 'plan.grant' THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
            WHERE role = q->>'role' AND space_id = (q->>'space')::UUID
                AND recipient_id = (q->>'recipient')::UUID;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target,
                opt.space_id, opt.recipient_id, opt.role, rev, TRUE);
        ELSE
            PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), target,
                (q->>'grant')::UUID, rev, TRUE);
        END IF;
        RETURN target;
    END IF;
    IF op = 'plan.schedule' THEN
        RETURN food_places.schedule_plan(h, actor, cmd, q);
    END IF;
    IF op = 'plan.event' THEN
        RETURN food_places.sync_plan_event(h, actor, cmd, q);
    END IF;
    IF op IN ('plan.postpone', 'plan.complete', 'plan.cancel') THEN
        RETURN food_places.lifecycle_plan(h, actor, cmd, q);
    END IF;
    RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION food_places.change_visit(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    target UUID := NULLIF(q->>'id', '')::UUID;
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    opt record;
    new_state TEXT := q->>'state';
    r account_platform.resources%ROWTYPE;
    v food_places.visits%ROWTYPE;
    updated INT;
BEGIN
    IF op = 'visit' THEN
        RETURN food_places.save_visit(h, actor, q);
    END IF;
    IF op IN ('visit.grant', 'visit.revoke') THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        PERFORM food_places.require_access(h, target, 'visit',
            CASE WHEN op = 'visit.grant' THEN 'owner' ELSE 'revoke' END, rev);
        IF op = 'visit.grant' THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
            WHERE role = q->>'role' AND space_id = (q->>'space')::UUID
                AND recipient_id = (q->>'recipient')::UUID;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target,
                opt.space_id, opt.recipient_id, opt.role, rev, TRUE);
        ELSE
            PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), target,
                (q->>'grant')::UUID, rev, TRUE);
        END IF;
        RETURN target;
    END IF;
    IF op = 'visit.delete' THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        PERFORM food_places.require_access(h, target, 'visit', 'owner', rev);
        -- Soft-delete only the Visit resource. Revoking grants removes access;
        -- Place, media, diary and expense sources are never touched here.
        UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
        WHERE resource_id = target AND revoked_at IS NULL;
        UPDATE account_platform.resources SET deleted_at = clock_timestamp()
            WHERE id = target;
        UPDATE food_places.visits SET updated_at = clock_timestamp()
            WHERE id = target;
        RETURN target;
    END IF;
    IF op = 'visit.respond' THEN
        IF new_state NOT IN ('confirmed', 'declined') OR rev < 1 THEN
            RAISE EXCEPTION 'invalid response' USING ERRCODE = '22023';
        END IF;
        SELECT * INTO r FROM account_platform.resources
        WHERE id = target AND module = 'M03' AND kind = 'visit' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR NOT app_internal.can_read_resource(h, target) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF rev <> r.version THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
        IF actor <> r.owner_id THEN
            PERFORM 1 FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
                AND s.state = 'active'
            WHERE g.resource_id = target AND g.grantee_id = actor AND g.revoked_at IS NULL
            FOR SHARE OF s, g;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        END IF;
        SELECT * INTO v FROM food_places.visits WHERE id = target;
        IF NOT FOUND OR v.created_by = actor THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE food_places.visit_participants SET state = new_state, responded_at = clock_timestamp()
        WHERE visit_id = target AND account_id = actor AND state <> new_state;
        GET DIAGNOSTICS updated = ROW_COUNT;
        IF updated = 0 THEN
            IF NOT EXISTS (SELECT FROM food_places.visit_participants
                WHERE visit_id = target AND account_id = actor) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            RETURN target;
        END IF;
        UPDATE food_places.visits SET updated_at = clock_timestamp()
            WHERE id = target;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target;
        RETURN target;
    END IF;
    RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION food_places.detach_plan_link(h TEXT, actor UUID, cmd UUID, p_link UUID)
RETURNS TEXT
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    l couple_calendar.event_source_links%ROWTYPE;
    inner_cmd UUID;
BEGIN
    SELECT * INTO l FROM couple_calendar.event_source_links WHERE id = p_link FOR UPDATE;
    IF NOT FOUND OR l.state NOT IN ('linked', 'pending_sync', 'conflict') THEN
        RETURN 'none';
    END IF;
    IF app_internal.can_unlink_event_source(h, l.event_id, l.id) THEN
        inner_cmd := md5(cmd::TEXT || ':unlink:' || l.id::TEXT)::UUID;
        PERFORM app_internal.unlink_calendar_source(h, inner_cmd, l.event_id, l.id, l.version);
        RETURN 'unlinked';
    END IF;
    -- The actor may edit the source without access to the linked Event. Keep
    -- the Event untouched and detach only at the source.
    UPDATE couple_calendar.event_source_links
    SET state = 'unavailable', pending_schedule = NULL, proposed_source_version = NULL,
        version = version+1, updated_at = clock_timestamp(), updated_by = actor
    WHERE id = l.id;
    RETURN 'unavailable';
END
$$;

CREATE FUNCTION food_places.goal_visits(h TEXT, g bucket_list.goals)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'value', CASE g.metric
        WHEN 'places' THEN count(DISTINCT v.place_id)
        WHEN 'visits' THEN count(v.id)
        END,
        'checked', statement_timestamp(), 'source', 'M03')
    FROM food_places.visits v
    JOIN food_places.places p ON p.id = v.place_id
    JOIN account_platform.resources r ON r.id = g.id
    WHERE app_internal.can_read_resource(h, g.id)
        AND app_internal.can_read_resource(h, v.id)
        AND app_internal.can_read_resource(h, p.id)
        AND NOT EXISTS (SELECT FROM bucket_list.goal_sources src
        WHERE src.goal_id = g.id AND src.source_id <> p.id)
        AND (g.from_date IS NULL OR v.visited_on >= g.from_date)
        AND (g.until_date IS NULL OR v.visited_on <= g.until_date)
        AND (g.participant = 'visible' OR EXISTS (
        SELECT FROM food_places.visit_participants vp
        WHERE vp.visit_id = v.id AND vp.account_id = r.owner_id
        AND vp.state = 'confirmed'))
$$;

CREATE FUNCTION food_places.lifecycle_plan(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    target UUID := (q->>'id')::UUID;
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    plan_row food_places.date_plans%ROWTYPE;
    l couple_calendar.event_source_links%ROWTYPE;
    choice TEXT := q->>'choice';
    event_outcome TEXT := 'none';
    link_outcome TEXT := 'none';
    transition JSONB;
BEGIN
    PERFORM food_places.require_access(h, target, 'date_plan', 'edit', rev);
    SELECT * INTO plan_row FROM food_places.date_plans WHERE id = target FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT lnk.* INTO l FROM couple_calendar.event_source_links lnk
    WHERE lnk.source_resource_id = target AND lnk.purpose = 'calendar'
        AND lnk.scope = 'event'
        AND lnk.state IN ('linked', 'pending_sync', 'conflict')
    ORDER BY lnk.created_at DESC LIMIT 1 FOR UPDATE;

    IF op = 'plan.postpone' THEN
        IF plan_row.status NOT IN ('idea', 'scheduled', 'postponed') THEN
            RAISE EXCEPTION 'plan unavailable' USING ERRCODE = '22023';
        END IF;
        IF l.id IS NOT NULL THEN
            event_outcome := CASE WHEN app_internal.can_read_resource(h, l.event_id)
            THEN 'kept' ELSE 'unavailable' END;
        END IF;
        transition := jsonb_build_object('action', 'postpone', 'eventOutcome', event_outcome,
            'at', clock_timestamp());
        UPDATE food_places.date_plans SET status = 'postponed',
            status_changed_at = CASE WHEN status <> 'postponed' THEN clock_timestamp()
            ELSE status_changed_at END,
            updated_at = clock_timestamp(), last_transition = transition
            WHERE id = target;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target;
        RETURN target;
    END IF;

    IF op = 'plan.complete' THEN
        IF plan_row.status <> 'scheduled' THEN
            RAISE EXCEPTION 'plan unavailable' USING ERRCODE = '22023';
        END IF;
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        event_outcome := CASE WHEN l.id IS NULL THEN 'none'
        WHEN app_internal.can_read_resource(h, l.event_id) THEN 'kept'
            ELSE 'unavailable' END;
        transition := jsonb_build_object('action', 'complete', 'eventOutcome', event_outcome,
            'visitCreated', FALSE, 'reviewCreated', FALSE, 'at', clock_timestamp());
        UPDATE food_places.date_plans SET status = 'completed', status_changed_at = clock_timestamp(),
            updated_at = clock_timestamp(), last_transition = transition
            WHERE id = target;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target;
        RETURN target;
    END IF;

    IF op = 'plan.cancel' THEN
        IF plan_row.status NOT IN ('idea', 'scheduled', 'postponed') THEN
            RAISE EXCEPTION 'plan unavailable' USING ERRCODE = '22023';
        END IF;
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        IF l.id IS NOT NULL AND COALESCE(choice, '') = '' THEN
            RAISE EXCEPTION 'explicit choice required' USING ERRCODE = '22023';
        END IF;
        choice := COALESCE(NULLIF(choice, ''), 'cancel_source_keep_event');
        IF choice NOT IN ('cancel_source_keep_event', 'cancel_source_cancel_event',
            'keep_source_cancel_event') THEN
            RAISE EXCEPTION 'invalid cancellation choice' USING ERRCODE = '22023';
        END IF;

        IF choice = 'keep_source_cancel_event' THEN
            IF l.id IS NULL THEN
                RAISE EXCEPTION 'calendar unavailable' USING ERRCODE = '42501';
            END IF;
            event_outcome := food_places.cancel_linked_event(h, cmd, l.event_id);
            IF event_outcome NOT IN ('cancelled', 'already_cancelled') THEN
                IF event_outcome = 'denied' THEN
                    RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
                ELSIF event_outcome = 'conflict' THEN
                    RAISE EXCEPTION 'calendar conflict' USING ERRCODE = '40001';
                ELSE
                    RAISE EXCEPTION 'calendar unavailable' USING ERRCODE = '22023';
                END IF;
            END IF;
            link_outcome := food_places.detach_plan_link(h, actor, cmd, l.id);
            transition := jsonb_build_object('action', 'cancel-event', 'choice', choice,
                'eventOutcome', event_outcome, 'linkOutcome', link_outcome, 'at', clock_timestamp());
            UPDATE food_places.date_plans SET updated_at = clock_timestamp(),
                last_transition = transition WHERE id = target;
            UPDATE account_platform.resources SET version = version+1
                WHERE id = target;
            RETURN target;
        END IF;

        IF l.id IS NOT NULL THEN
            IF choice = 'cancel_source_keep_event' THEN
                event_outcome := CASE WHEN app_internal.can_read_resource(h, l.event_id)
                THEN 'kept' ELSE 'unavailable' END;
            ELSE
                event_outcome := food_places.cancel_linked_event(h, cmd, l.event_id);
            END IF;
            link_outcome := food_places.detach_plan_link(h, actor, cmd, l.id);
        END IF;
        transition := jsonb_build_object('action', 'cancel', 'choice', choice,
            'eventOutcome', event_outcome, 'linkOutcome', link_outcome,
            'visitCreated', FALSE, 'reviewCreated', FALSE, 'at', clock_timestamp());
        UPDATE food_places.date_plans SET status = 'cancelled', status_changed_at = clock_timestamp(),
            updated_at = clock_timestamp(), last_transition = transition
            WHERE id = target;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target;
        RETURN target;
    END IF;

    RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION food_places.plan_card(h TEXT, p food_places.date_plans)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT food_places.access_info(h, p.id) || jsonb_build_object(
        'name', p.name, 'status', p.status, 'notes', p.notes,
        'budget', p.estimated_budget, 'created', p.created_at, 'updated', p.updated_at,
        'statusChangedAt', p.status_changed_at, 'lastTransition', p.last_transition,
        'place', CASE WHEN app_internal.can_read_resource(h, p.primary_place_id) THEN (
        SELECT jsonb_build_object('id', pl.id, 'name', pl.name, 'branch', pl.details->>'branch',
        'categories', pl.categories, 'area', pl.details->>'area', 'address', pl.details->>'address')
        FROM food_places.places pl WHERE pl.id = p.primary_place_id)
        ELSE jsonb_build_object('unavailable', TRUE) END,
        'collection', CASE WHEN p.collection_id IS NOT NULL
        AND app_internal.can_read_resource(h, p.collection_id) THEN (
        SELECT jsonb_build_object('id', c.id, 'name', c.name, 'wishlist', c.is_wishlist)
        FROM food_places.collections c WHERE c.id = p.collection_id) END,
        'participants', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('account', pa.account_id,
        'name', COALESCE(pr.display_name, 'Người đồng hành'), 'role', pa.role, 'state', pa.state)
        ORDER BY CASE pa.role WHEN 'creator' THEN 0 ELSE 1 END, pa.account_id)
        FROM food_places.date_plan_participants pa
        LEFT JOIN account_platform.profiles pr ON pr.user_id = pa.account_id
        WHERE pa.plan_id = p.id), '[]'::JSONB),
        'calendar', (
        SELECT CASE WHEN app_internal.can_read_resource(h, e.id) THEN jsonb_build_object(
        'id', e.id, 'version', e.version, 'title', e.title, 'category', e.category, 'status', e.status,
        'isAllDay', e.is_all_day, 'startDate', e.start_date, 'endDate', e.end_date,
        'timeZone', e.time_zone, 'startLocal', e.start_local, 'endLocal', e.end_local,
        'startAt', e.start_at, 'endAt', e.end_at,
        'link', l.id, 'linkVersion', l.version, 'linkState', l.state,
        'review', app_internal.calendar_source_review(h, e.id, l.id),
        'canCancel', app_internal.can_manage_calendar_event(h, e.id)
        AND e.status IN ('tentative', 'confirmed')
        AND NOT EXISTS (SELECT FROM couple_calendar.event_series s
        WHERE s.event_id = e.id))
        ELSE jsonb_build_object('unavailable', TRUE) END
        FROM couple_calendar.event_source_links l
        JOIN couple_calendar.events e ON e.id = l.event_id
        WHERE l.source_resource_id = p.id AND l.purpose = 'calendar'
        AND l.scope = 'event'
        AND l.state IN ('linked', 'pending_sync', 'conflict')
        ORDER BY l.created_at DESC LIMIT 1))
$$;

CREATE FUNCTION food_places.read_plans(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := (q->>'plan')::UUID;
    result JSONB;
BEGIN
    IF target IS NOT NULL THEN
        SELECT food_places.plan_card(h, p) INTO result FROM food_places.date_plans p
        WHERE p.id = target AND app_internal.can_read_resource(h, p.id);
        IF result IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN result;
    END IF;
    SELECT jsonb_build_object('plans', COALESCE(jsonb_agg(food_places.plan_card(h, p)
        ORDER BY p.updated_at DESC, p.id), '[]'::JSONB)) INTO result
    FROM food_places.date_plans p
    WHERE app_internal.can_read_resource(h, p.id)
        AND (NULLIF(q->>'place', '') IS NULL OR p.primary_place_id = (q->>'place')::UUID)
        AND (NULLIF(q->>'status', '') IS NULL OR p.status = q->>'status');
    RETURN result;
EXCEPTION
    WHEN data_exception THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION food_places.read_visits(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    place_filter UUID;
    from_date DATE;
    to_date DATE;
    participant_filter UUID;
    participant_input TEXT;
    year_filter INT;
    category_filter TEXT := COALESCE(q->>'category', '');
    page_size INT := 24;
    result JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    target := NULLIF(q->>'visit', '')::UUID;
    IF target IS NOT NULL THEN
        SELECT food_places.visit_card(h, v) INTO result FROM food_places.visits v
        WHERE v.id = target AND app_internal.can_read_resource(h, v.id);
        IF result IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN result;
    END IF;
    place_filter := NULLIF(q->>'place', '')::UUID;
    from_date := NULLIF(q->>'from', '')::DATE;
    to_date := NULLIF(q->>'to', '')::DATE;
    year_filter := NULLIF(q->>'year', '')::INT;
    IF from_date IS NOT NULL AND to_date IS NOT NULL AND from_date > to_date THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END IF;
    IF year_filter IS NOT NULL AND (year_filter < 1900 OR year_filter > 2100) THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END IF;
    IF place_filter IS NOT NULL AND NOT EXISTS (
        SELECT FROM food_places.places p WHERE p.id = place_filter
        AND app_internal.can_read_resource(h, p.id)) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    participant_input := NULLIF(q->>'participant', '');
    IF participant_input = 'me' THEN
        participant_filter := actor;
    ELSE
        participant_filter := participant_input::UUID;
    END IF;
    IF participant_filter IS NOT NULL AND participant_filter <> actor THEN
        IF NOT EXISTS (
            SELECT FROM account_platform.couple_memberships mine
            JOIN account_platform.couple_spaces s ON s.id = mine.space_id
            AND s.state = 'active'
            JOIN account_platform.couple_memberships peer ON peer.space_id = s.id
            WHERE mine.account_id = actor AND peer.account_id = participant_filter) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    END IF;
    -- Only Visits whose own ACL allows the caller enter matches; private Visit
    -- rows never contribute to another viewer's history or count.
    WITH visible AS MATERIALIZED (
        SELECT v.* FROM food_places.visits v
        WHERE app_internal.can_read_resource(h, v.id)
        AND (place_filter IS NULL OR v.place_id = place_filter)
        AND (from_date IS NULL OR v.visited_on >= from_date)
        AND (to_date IS NULL OR v.visited_on <= to_date)
        AND (year_filter IS NULL OR extract(year FROM v.visited_on)::INT = year_filter)
        AND (category_filter = '' OR EXISTS (
        SELECT FROM food_places.places p WHERE p.id = v.place_id
        AND app_internal.can_read_resource(h, p.id)
        AND category_filter = ANY(p.categories)))
        AND (participant_filter IS NULL OR EXISTS (
        SELECT FROM food_places.visit_participants vp
        WHERE vp.visit_id = v.id AND vp.account_id = participant_filter
        AND vp.state = 'confirmed'))
    ), matches AS MATERIALIZED (
        SELECT v.id, row_number() OVER (ORDER BY v.visited_on DESC,
        v.visited_time DESC NULLS LAST, v.created_at DESC, v.id DESC) AS pos
        FROM visible v
    ), page AS (
        SELECT * FROM matches ORDER BY pos
        LIMIT page_size OFFSET GREATEST(0, COALESCE((q->>'offset')::INT, 0))
    )
    SELECT jsonb_build_object('count', (SELECT count(*) FROM matches),
        'distinctPlaces', (SELECT count(DISTINCT v.place_id) FROM visible v),
        'size', page_size,
        'visits', COALESCE(jsonb_agg(food_places.visit_card(h, v) ORDER BY page.pos), '[]'))
    INTO result FROM page JOIN food_places.visits v USING(id);
    RETURN result;
EXCEPTION
    WHEN data_exception THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION food_places.save_plan(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := (q->>'id')::UUID;
    title TEXT := btrim(q->>'name');
    place_id UUID := (q->>'place')::UUID;
    selected_collection UUID := (q->>'collection')::UUID;
    existing food_places.date_plans%ROWTYPE;
    notes_text TEXT;
    budget_val NUMERIC;
    opt record;
    visibility TEXT := COALESCE(q->>'visibility', 'private');
BEGIN
    IF jsonb_typeof(q->'name') IS DISTINCT FROM 'string' OR COALESCE(title, '') = ''
        OR length(title) > 160 OR title !~ '[^[:space:]]'
        OR jsonb_typeof(q->'place') IS DISTINCT FROM 'string' OR place_id IS NULL THEN
        RAISE EXCEPTION 'invalid plan' USING ERRCODE = '22023';
    END IF;
    IF (q ? 'notes') AND jsonb_typeof(q->'notes') NOT IN ('string', 'null') THEN
        RAISE EXCEPTION 'invalid notes' USING ERRCODE = '22023';
    END IF;
    IF COALESCE(length(q->>'notes'), 0) > 4000 THEN
        RAISE EXCEPTION 'invalid notes' USING ERRCODE = '22023';
    END IF;
    IF (q ? 'budget') AND q->'budget' IS NOT NULL AND q->'budget' <> 'null'::JSONB THEN
        IF jsonb_typeof(q->'budget') <> 'number' THEN
            RAISE EXCEPTION 'invalid budget' USING ERRCODE = '22023';
        END IF;
        budget_val := (q->>'budget')::NUMERIC;
        IF budget_val < 0 OR budget_val > 999999999999.99 THEN
            RAISE EXCEPTION 'invalid budget' USING ERRCODE = '22023';
        END IF;
    END IF;
    IF selected_collection IS NOT NULL AND NOT EXISTS (
        SELECT FROM food_places.collections c WHERE c.id = selected_collection
        AND NOT c.is_archived
        AND app_internal.can_read_resource(h, c.id)) THEN
        RAISE EXCEPTION 'collection unavailable' USING ERRCODE = '42501';
    END IF;
    IF target IS NULL THEN
        IF NOT EXISTS (SELECT FROM food_places.places p WHERE p.id = place_id
            AND NOT p.is_archived)
            OR NOT app_internal.can_read_resource(h, place_id) THEN
            RAISE EXCEPTION 'place unavailable' USING ERRCODE = '42501';
        END IF;
        IF visibility NOT IN ('private', 'shared') THEN
            RAISE EXCEPTION 'invalid visibility' USING ERRCODE = '22023';
        END IF;
        IF visibility = 'shared' AND q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        target := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
        VALUES (target, 'M03', 'date_plan', actor);
        INSERT INTO food_places.date_plans(id, primary_place_id, name, notes, estimated_budget,
            collection_id, created_by)
        VALUES (target, place_id, title, COALESCE(q->>'notes', ''), budget_val, selected_collection,
            actor);
        INSERT INTO food_places.date_plan_participants(plan_id, account_id, role, state)
        VALUES (target, actor, 'creator', 'confirmed');
        IF COALESCE((q->>'proposePartner')::BOOLEAN, FALSE) THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target) LIMIT 1;
            IF FOUND THEN
                INSERT INTO food_places.date_plan_participants(plan_id, account_id, role, state)
                VALUES (target, opt.recipient_id, 'partner', 'proposed')
                ON CONFLICT(plan_id, account_id) DO NOTHING;
            END IF;
        END IF;
        IF visibility = 'shared' THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
            WHERE role = COALESCE(NULLIF(q->>'role', ''), 'editor') LIMIT 1;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target,
                opt.space_id, opt.recipient_id, opt.role, 1, TRUE);
        END IF;
        RETURN target;
    END IF;
    PERFORM food_places.require_access(h, target, 'date_plan', 'edit', COALESCE((q->>'version')::BIGINT,
        0));
    SELECT * INTO existing FROM food_places.date_plans WHERE id = target;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT FROM food_places.places p WHERE p.id = place_id
        AND NOT p.is_archived)
        OR NOT app_internal.can_read_resource(h, place_id) THEN
        RAISE EXCEPTION 'place unavailable' USING ERRCODE = '42501';
    END IF;
    notes_text := CASE WHEN q ? 'notes' THEN COALESCE(q->>'notes', '')
        ELSE existing.notes END;
    budget_val := CASE WHEN q ? 'budget' THEN budget_val ELSE existing.estimated_budget END;
    selected_collection := CASE WHEN q ? 'collection' THEN selected_collection
        ELSE existing.collection_id END;
    UPDATE food_places.date_plans SET primary_place_id = place_id, name = title, notes = notes_text,
        estimated_budget = budget_val, collection_id = selected_collection, updated_at =
        clock_timestamp()
    WHERE id = target;
    IF COALESCE((q->>'proposePartner')::BOOLEAN, FALSE) THEN
        SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target) LIMIT 1;
        IF FOUND THEN
            INSERT INTO food_places.date_plan_participants(plan_id, account_id, role, state)
            VALUES (target, opt.recipient_id, 'partner', 'proposed')
            ON CONFLICT(plan_id, account_id) DO NOTHING;
        END IF;
    END IF;
    UPDATE account_platform.resources SET version = version+1 WHERE id = target;
    RETURN target;
END
$$;

CREATE FUNCTION food_places.save_visit(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
<<visit_values>>
DECLARE
    target UUID;
    place_id UUID;
    date_text TEXT := q->>'date';
    date_val DATE;
    time_val TIME := NULL;
    notes_text TEXT;
    activity_text TEXT;
    existing food_places.visits%ROWTYPE;
    plan_id UUID;
    opt record;
    partner UUID;
    visibility TEXT := COALESCE(q->>'visibility', 'private');
    role_input TEXT := COALESCE(NULLIF(q->>'role', ''), 'editor');
    owner_actor BOOLEAN;
    new_notes TEXT;
    new_activity TEXT;
BEGIN
    target := NULLIF(q->>'id', '')::UUID;
    IF jsonb_typeof(q->'place') IS DISTINCT FROM 'string'
        OR COALESCE(q->>'place', '') = ''
        OR jsonb_typeof(q->'date') IS DISTINCT FROM 'string'
        OR COALESCE(date_text, '') !~ '^\d{4}-\d{2}-\d{2}$' THEN
        RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
    END IF;
    place_id := q->>'place';
    date_val := date_text::DATE;
    IF date_val < DATE '1900-01-01' OR date_val > DATE '2100-12-31' THEN
        RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
    END IF;
    IF (q ? 'time') AND q->'time' IS NOT NULL AND q->'time' <> 'null'::JSONB THEN
        IF jsonb_typeof(q->'time') <> 'string' THEN
            RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
        END IF;
        IF btrim(q->>'time') <> '' THEN
            IF btrim(q->>'time') !~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$' THEN
                RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
            END IF;
            time_val := btrim(q->>'time')::TIME;
        END IF;
    END IF;
    IF (q ? 'notes') AND jsonb_typeof(q->'notes') NOT IN ('string', 'null') THEN
        RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
    END IF;
    IF (q ? 'activity') AND jsonb_typeof(q->'activity') NOT IN ('string', 'null') THEN
        RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
    END IF;
    IF COALESCE(length(q->>'notes'), 0) > 4000 OR COALESCE(length(q->>'activity'), 0) > 4000 THEN
        RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
    END IF;
    IF (q ? 'proposePartner') AND q->'proposePartner' IS NOT NULL
        AND jsonb_typeof(q->'proposePartner') <> 'boolean' THEN
        RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
    END IF;
    IF (q ? 'plan') AND q->'plan' IS NOT NULL AND q->'plan' <> 'null'::JSONB
        AND jsonb_typeof(q->'plan') <> 'string' THEN
        RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
    END IF;
    plan_id := CASE WHEN q ? 'plan' THEN NULLIF(q->>'plan', '')::UUID
        ELSE NULL END;
    IF plan_id IS NOT NULL AND NOT EXISTS (
        SELECT FROM food_places.date_plans dp WHERE dp.id = plan_id
        AND app_internal.can_read_resource(h, dp.id)) THEN
        RAISE EXCEPTION 'plan unavailable' USING ERRCODE = '42501';
    END IF;

    IF target IS NULL THEN
        IF visibility NOT IN ('private', 'shared') OR role_input NOT IN ('editor', 'viewer') THEN
            RAISE EXCEPTION 'invalid visit' USING ERRCODE = '22023';
        END IF;
        IF NOT EXISTS (SELECT FROM food_places.places p WHERE p.id = place_id
            AND NOT p.is_archived)
            OR NOT app_internal.can_read_resource(h, place_id) THEN
            RAISE EXCEPTION 'place unavailable' USING ERRCODE = '42501';
        END IF;
        IF visibility = 'shared' AND q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        target := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
        VALUES (target, 'M03', 'visit', actor);
        INSERT INTO food_places.visits(id, place_id, plan_id, visited_on, visited_time,
            notes, activity, created_by)
        VALUES (target, place_id, plan_id, date_val, time_val, COALESCE(q->>'notes', ''),
            COALESCE(q->>'activity', ''), actor);
        INSERT INTO food_places.visit_participants(visit_id, account_id, state, responded_at)
        VALUES (target, actor, 'confirmed', clock_timestamp());
        IF COALESCE((q->>'proposePartner')::BOOLEAN, FALSE) THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target) LIMIT 1;
            IF FOUND THEN
                INSERT INTO food_places.visit_participants(visit_id, account_id, state)
                VALUES (target, opt.recipient_id, 'proposed')
                ON CONFLICT(visit_id, account_id) DO NOTHING;
            END IF;
        END IF;
        IF visibility = 'shared' THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
            WHERE role = role_input LIMIT 1;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target,
                opt.space_id, opt.recipient_id, opt.role, 1, TRUE);
        END IF;
        RETURN target;
    END IF;

    PERFORM food_places.require_access(h, target, 'visit', 'edit', COALESCE((q->>'version')::BIGINT,
        0));
    SELECT * INTO existing FROM food_places.visits WHERE id = target FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF existing.place_id IS DISTINCT FROM place_id THEN
        IF NOT EXISTS (SELECT FROM food_places.places p WHERE p.id = place_id
            AND NOT p.is_archived)
            OR NOT app_internal.can_read_resource(h, place_id) THEN
            RAISE EXCEPTION 'place unavailable' USING ERRCODE = '42501';
        END IF;
    ELSIF NOT app_internal.can_read_resource(h, existing.place_id) THEN
        RAISE EXCEPTION 'place unavailable' USING ERRCODE = '42501';
    END IF;
    new_notes := CASE WHEN q ? 'notes' THEN COALESCE(q->>'notes', '')
        ELSE existing.notes END;
    new_activity := CASE WHEN q ? 'activity' THEN COALESCE(q->>'activity', '')
        ELSE existing.activity END;
    notes_text := new_notes;
    activity_text := new_activity;
    plan_id := CASE WHEN q ? 'plan' THEN plan_id ELSE existing.plan_id END;
    UPDATE food_places.visits SET place_id = visit_values.place_id, plan_id = visit_values.plan_id,
        visited_on = date_val,
        visited_time = CASE WHEN q ? 'time' THEN time_val ELSE existing.visited_time END,
        notes = notes_text, activity = activity_text, updated_at = clock_timestamp()
        WHERE id = target;
    IF COALESCE((q->>'proposePartner')::BOOLEAN, FALSE) THEN
        SELECT EXISTS (SELECT FROM account_platform.resources
            WHERE id = target AND owner_id = actor) INTO owner_actor;
        IF owner_actor THEN
            SELECT recipient_id INTO partner FROM app_internal.resource_sharing_options(h, target)
                LIMIT 1;
            IF partner IS NULL THEN
                SELECT g.grantee_id INTO partner FROM account_platform.resource_grants g
                JOIN account_platform.couple_spaces s ON s.id = g.space_id
                    AND s.state = 'active'
                WHERE g.resource_id = target AND g.revoked_at IS NULL
                    AND g.grantee_id <> actor
                ORDER BY g.granted_at DESC LIMIT 1;
            END IF;
            IF partner IS NOT NULL THEN
                INSERT INTO food_places.visit_participants(visit_id, account_id, state)
                VALUES (target, partner, 'proposed')
                ON CONFLICT(visit_id, account_id) DO NOTHING;
            END IF;
        END IF;
    END IF;
    UPDATE account_platform.resources SET version = version+1 WHERE id = target;
    RETURN target;
END
$_$;

CREATE FUNCTION food_places.schedule_plan(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := (q->>'id')::UUID;
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    schedule JSONB := q->'schedule';
    plan_row food_places.date_plans%ROWTYPE;
    res account_platform.resources%ROWTYPE;
    next_version BIGINT;
    link_id UUID;
    event_id UUID;
    l_version BIGINT;
    e_version BIGINT;
    outcome JSONB;
    inner_cmd UUID;
BEGIN
    IF app_internal.valid_calendar_schedule(schedule) IS NOT TRUE THEN
        RAISE EXCEPTION 'invalid schedule' USING ERRCODE = '22023';
    END IF;
    PERFORM food_places.require_access(h, target, 'date_plan', 'edit', rev);
    SELECT * INTO plan_row FROM food_places.date_plans WHERE id = target FOR UPDATE;
    IF NOT FOUND OR plan_row.status IN ('completed', 'cancelled') THEN
        RAISE EXCEPTION 'plan unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO res FROM account_platform.resources WHERE id = target;
    SELECT l.id, l.event_id, l.version, e.version INTO link_id, event_id, l_version, e_version
    FROM couple_calendar.event_source_links l
    JOIN couple_calendar.events e ON e.id = l.event_id
    WHERE l.source_resource_id = target AND l.purpose = 'calendar'
        AND l.scope = 'event'
        AND l.state IN ('linked', 'pending_sync', 'conflict')
    ORDER BY l.created_at DESC LIMIT 1;
    IF link_id IS NULL THEN
        UPDATE food_places.date_plans SET status = 'scheduled',
            status_changed_at = CASE WHEN status <> 'scheduled' THEN clock_timestamp()
            ELSE status_changed_at END,
            updated_at = clock_timestamp() WHERE id = target;
        IF plan_row.status <> 'scheduled' THEN
            UPDATE account_platform.resources SET version = version+1
                WHERE id = target
            RETURNING version INTO next_version;
        ELSE
            next_version := res.version;
        END IF;
        inner_cmd := md5(cmd::TEXT || ':plan-event')::UUID;
        event_id := app_internal.add_calendar_source_event(h, inner_cmd, target, next_version,
            LEFT(plan_row.name, 160), 'couple_date'::TEXT, NULLIF(plan_row.notes, ''),
            'confirmed'::TEXT, schedule, NULL::TEXT);
        RETURN target;
    END IF;
    IF plan_row.status <> 'scheduled' THEN
        UPDATE food_places.date_plans SET status = 'scheduled',
            status_changed_at = clock_timestamp(), updated_at = clock_timestamp()
            WHERE id = target;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target
        RETURNING version INTO next_version;
    ELSE
        next_version := res.version;
        UPDATE food_places.date_plans SET updated_at = clock_timestamp()
            WHERE id = target;
    END IF;
    inner_cmd := md5(cmd::TEXT || ':plan-sync')::UUID;
    outcome := app_internal.sync_calendar_source_time(h, inner_cmd, event_id, link_id,
        e_version, l_version, next_version, 'propose'::TEXT, schedule);
    UPDATE food_places.date_plans SET updated_at = clock_timestamp()
        WHERE id = target;
    RETURN target;
END
$$;

CREATE FUNCTION food_places.sync_plan_event(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := (q->>'id')::UUID;
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    link_id UUID := (q->>'link')::UUID;
    linked_event UUID := (q->>'event')::UUID;
    action TEXT := q->>'action';
    inner_cmd UUID;
    outcome JSONB;
BEGIN
    IF action NOT IN ('apply', 'keep', 'confirm') OR link_id IS NULL
        OR linked_event IS NULL
        OR COALESCE((q->>'eventVersion')::BIGINT, 0) < 1
        OR COALESCE((q->>'linkVersion')::BIGINT, 0) < 1
        OR COALESCE((q->>'sourceVersion')::BIGINT, 0) < 1 THEN
        RAISE EXCEPTION 'invalid event sync' USING ERRCODE = '22023';
    END IF;
    PERFORM food_places.require_access(h, target, 'date_plan', 'edit', rev);
    IF NOT EXISTS (SELECT FROM couple_calendar.event_source_links l
        WHERE l.id = link_id AND l.event_id = linked_event AND l.source_resource_id = target
        AND l.purpose = 'calendar' AND l.scope = 'event'
        AND l.state IN ('linked', 'pending_sync', 'conflict')) THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    inner_cmd := md5(cmd::TEXT || ':plan-event')::UUID;
    outcome := app_internal.sync_calendar_source_time(h, inner_cmd, linked_event, link_id,
        (q->>'eventVersion')::BIGINT, (q->>'linkVersion')::BIGINT, (q->>'sourceVersion')::BIGINT,
        action, NULL::JSONB);
    UPDATE food_places.date_plans SET updated_at = clock_timestamp()
        WHERE id = target;
    RETURN target;
END
$$;

CREATE FUNCTION food_places.visit_card(h TEXT, v food_places.visits)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT food_places.access_info(h, v.id) || jsonb_build_object(
        'date', to_char(v.visited_on, 'YYYY-MM-DD'),
        'time', to_char(v.visited_time, 'HH24:MI'),
        'notes', v.notes, 'activity', v.activity,
        'created', v.created_at, 'updated', v.updated_at,
        'place', CASE WHEN app_internal.can_read_resource(h, v.place_id) THEN (
        SELECT jsonb_build_object('id', pl.id, 'name', pl.name, 'branch', pl.details->>'branch',
        'categories', pl.categories, 'area', pl.details->>'area', 'address', pl.details->>'address')
        FROM food_places.places pl WHERE pl.id = v.place_id)
        ELSE jsonb_build_object('unavailable', TRUE) END,
        'plan', CASE WHEN v.plan_id IS NULL THEN NULL
        WHEN app_internal.can_read_resource(h, v.plan_id) THEN (
        SELECT jsonb_build_object('id', dp.id, 'name', dp.name, 'status', dp.status)
        FROM food_places.date_plans dp WHERE dp.id = v.plan_id)
        ELSE jsonb_build_object('unavailable', TRUE) END,
        'participants', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('account', pa.account_id,
        'name', COALESCE(pr.display_name, 'Người đồng hành'),
        'role', CASE WHEN pa.account_id = v.created_by THEN 'creator'
        ELSE 'partner' END,
        'state', pa.state, 'me', pa.account_id = app_internal.session_actor(h))
        ORDER BY CASE WHEN pa.account_id = v.created_by THEN 0 ELSE 1 END, pa.account_id)
        FROM food_places.visit_participants pa
        LEFT JOIN account_platform.profiles pr ON pr.user_id = pa.account_id
        WHERE pa.visit_id = v.id), '[]'::JSONB))
$$;
