-- Travel Planner / Links

CREATE FUNCTION travel_planner.change_source(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    trip UUID := (q->>'tripId')::UUID;
    target UUID := (q->>'id')::UUID;
    op TEXT := q->>'op';
    rev BIGINT := (q->>'version')::BIGINT;
    event_rev BIGINT := (q->>'eventVersion')::BIGINT;
    binding_rev BIGINT := (q->>'linkVersion')::BIGINT;
    a travel_planner.activities%ROWTYPE;
    l couple_calendar.event_source_links%ROWTYPE;
    e couple_calendar.events%ROWTYPE;
    visit UUID := (q->>'visit')::UUID;
    event_id_val UUID := (q->>'eventId')::UUID;
    schedule JSONB;
BEGIN
    IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    PERFORM travel_planner.require_trip_access(h, trip, 'edit');
    IF EXISTS (SELECT FROM travel_planner.trips WHERE id = trip AND (is_archived
        OR status = 'cancelled')) THEN
        RAISE EXCEPTION 'trip conflict' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO a FROM travel_planner.activities WHERE id = target
        AND trip_id = trip
        AND app_internal.can_read_resource(h, id) FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM FROM account_platform.resources WHERE id = target AND version = rev
        AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'activity conflict' USING ERRCODE = '40001';
    END IF;

    IF op IN ('source.visit', 'source.unvisit') THEN
        IF op = 'source.unvisit' THEN
            DELETE FROM travel_planner.activity_visit_links WHERE activity_id = a.id
                AND actor_id = actor;
            RETURN target;
        END IF;
        IF a.status <> 'completed' OR a.place_id IS NULL OR NOT app_internal.can_read_resource(h, a.place_id)
            THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF EXISTS (SELECT FROM travel_planner.activity_visit_links
            WHERE activity_id = a.id AND actor_id = actor) THEN
            RAISE EXCEPTION 'visit conflict' USING ERRCODE = '40001';
        END IF;
        IF visit IS NULL THEN
            visit := app_internal.write_food_places(h, gen_random_uuid(), jsonb_build_object('op',
                'visit',
                'place', a.place_id, 'date', q->>'date', 'time', q->>'time', 'visibility', 'private'));
        END IF;
        PERFORM FROM food_places.visits v WHERE v.id = visit AND v.place_id = a.place_id
            AND app_internal.can_read_resource(h, v.id) FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        INSERT INTO travel_planner.activity_visit_links(activity_id, visit_id, actor_id)
            VALUES (a.id, visit, actor);
        RETURN target;
    END IF;

    schedule := travel_planner.event_schedule(a);
    SELECT * INTO l FROM couple_calendar.event_source_links WHERE source_resource_id = target
        AND purpose = 'calendar' AND scope = 'event' AND state IN ('linked', 'pending_sync',
        'conflict') FOR UPDATE;
    IF op IN ('source.create', 'source.link') THEN
        IF l.id IS NOT NULL OR a.status IN ('cancelled', 'skipped') THEN
            RAISE EXCEPTION 'calendar conflict' USING ERRCODE = '40001';
        END IF;
        IF op = 'source.create' THEN
            PERFORM app_internal.add_calendar_source_event(h, gen_random_uuid(), a.id, rev,
                LEFT(a.title, 160), 'trip', NULL, 'confirmed', schedule, NULL);
        ELSE
            IF event_rev IS NULL OR NOT EXISTS (SELECT FROM couple_calendar.events ce
                WHERE ce.id = event_id_val AND ce.status IN ('tentative', 'confirmed')
                AND NOT ce.is_all_day
                AND app_internal.can_read_resource(h, ce.id) AND app_internal.can_manage_calendar_event
                (h, ce.id)
                AND NOT EXISTS (SELECT FROM couple_calendar.event_series
                WHERE event_id = ce.id)) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.link_calendar_source(h, gen_random_uuid(), event_id_val, a.id,
                'calendar', 'event', NULL, event_rev, rev);
        END IF;
        RETURN target;
    END IF;
    IF l.id IS NULL OR l.event_id IS DISTINCT FROM event_id_val OR l.id IS DISTINCT
        FROM (q->>'linkId')::UUID
        OR NOT app_internal.can_read_resource(h, l.event_id) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO e FROM couple_calendar.events WHERE id = l.event_id FOR UPDATE;
    IF l.version IS DISTINCT FROM binding_rev OR e.version IS DISTINCT
        FROM event_rev THEN
        RAISE EXCEPTION 'calendar conflict' USING ERRCODE = '40001';
    END IF;
    IF op IN ('source.unlink', 'source.cancel') THEN
        IF op = 'source.cancel' THEN
            IF COALESCE(q->>'choice', '') NOT IN ('activity', 'event', 'both') THEN
                RAISE EXCEPTION 'invalid choice' USING ERRCODE = '22023';
            END IF;
            IF q->>'choice' IN ('event', 'both') THEN
                PERFORM app_internal.cancel_calendar_event(h, gen_random_uuid(), e.id, e.version,
                    'event', TRUE);
            END IF;
            IF q->>'choice' IN ('activity', 'both') THEN
                PERFORM travel_planner.change_itinerary(h, actor, gen_random_uuid(),
                    q || jsonb_build_object('op', 'activity.status', 'status', 'cancelled'));
            END IF;
        END IF;
        PERFORM app_internal.unlink_calendar_source(h, gen_random_uuid(), e.id, l.id, l.version);
    ELSIF op = 'source.pull' THEN
        IF e.is_all_day OR e.status NOT IN ('tentative', 'confirmed')
            OR NOT app_internal.can_propose_calendar_source(h, e.id, l.id) THEN
            RAISE EXCEPTION 'calendar unavailable' USING ERRCODE = '42501';
        END IF;
        UPDATE travel_planner.activities SET start_local = e.start_local, start_at = e.start_at,
            start_offset_minutes = e.start_offset_minutes, end_local = e.end_local, end_at = e.end_at,
            end_offset_minutes = e.end_offset_minutes, time_zone = e.time_zone,
            day_id = (SELECT d.id FROM travel_planner.trip_days d WHERE d.trip_id = trip
            AND d.calendar_date = e.start_date ORDER BY d.day_index LIMIT 1), updated_at =
            clock_timestamp()
        WHERE id = a.id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = a.id;
        IF l.state <> 'linked' THEN
            PERFORM app_internal.sync_calendar_source_time(h, gen_random_uuid(), e.id, l.id, e.version,
                l.version, rev+1,
                CASE WHEN l.state = 'conflict' THEN 'keep' ELSE 'confirm' END, NULL);
        END IF;
    ELSIF op IN ('source.push', 'source.apply') THEN
        IF op = 'source.apply' AND (l.pending_schedule IS DISTINCT
            FROM schedule OR schedule IS NULL) THEN
            RAISE EXCEPTION 'calendar conflict' USING ERRCODE = '40001';
        END IF;
        PERFORM app_internal.sync_calendar_source_time(h, gen_random_uuid(), e.id, l.id, e.version,
            l.version, rev,
            CASE WHEN op = 'source.apply' THEN 'apply' ELSE 'propose' END,
            CASE WHEN op = 'source.push' THEN schedule END);
    ELSE
        RAISE EXCEPTION 'invalid source op' USING ERRCODE = '22023';
    END IF;
    UPDATE travel_planner.activities SET failed_sync_link = NULL WHERE id = a.id
        AND failed_sync_link IS NOT NULL;
    RETURN target;
END
$$;

CREATE FUNCTION travel_planner.expense_targets_0344(h TEXT, trip UUID)
RETURNS SETOF UUID
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT trip WHERE app_internal.can_read_resource(h, trip)
    UNION SELECT a.id FROM travel_planner.activities a WHERE a.trip_id = trip
        AND app_internal.can_read_resource(h, a.id)
    UNION SELECT b.id FROM travel_planner.bookings b WHERE b.trip_id = trip
        AND app_internal.can_read_resource(h, b.id)
$$;

CREATE FUNCTION travel_planner.link_options(h TEXT, target UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    a travel_planner.activities%ROWTYPE;
BEGIN
    SELECT * INTO a FROM travel_planner.activities WHERE id = target
        AND app_internal.can_read_resource(h, id)
        AND app_internal.can_read_resource(h, trip_id);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN jsonb_build_object(
        'visits', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', v.id, 'date', v.visited_on,
        'time', v.visited_time)
        ORDER BY v.visited_on DESC) FROM food_places.visits v WHERE v.place_id = a.place_id
        AND a.status = 'completed'
        AND app_internal.can_read_resource(h, a.place_id) AND app_internal.can_read_resource(h, v.id)),
        '[]'),
        'events', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', e.id, 'version', e.version,
        'title', e.title, 'start', e.start_local)
        ORDER BY e.start_at) FROM couple_calendar.events e
        WHERE e.status IN ('tentative', 'confirmed') AND NOT e.is_all_day
        AND app_internal.can_read_resource(h, e.id)
        AND app_internal.can_manage_calendar_event(h, e.id)
        AND NOT EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id = e.id)), '[]'));
END
$$;

CREATE FUNCTION travel_planner.read_place_options(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    search_text TEXT := lower(btrim(COALESCE(q->>'text', '')));
    category_filter TEXT := NULLIF(q->>'category', '');
BEGIN
    RETURN jsonb_build_object(
        'places', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'id', p.id,
        'name', p.name,
        'categories', p.categories,
        'address', COALESCE(p.details->>'address', ''),
        'area', COALESCE(p.details->>'area', ''),
        'coordinates', COALESCE(p.details->>'coordinates', ''),
        'isShared', EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = p.id AND g.revoked_at IS NULL
    )
    ) ORDER BY lower(p.name), p.id)
        FROM (
        SELECT p.* FROM food_places.places p
        JOIN account_platform.resources r ON r.id = p.id
        WHERE r.module = 'M03' AND r.kind = 'place' AND r.deleted_at IS NULL
        AND NOT p.is_archived AND app_internal.can_read_resource(h, p.id)
        AND (category_filter IS NULL OR category_filter = ANY(p.categories))
        AND (search_text = '' OR strpos(lower(concat_ws(' ',
        p.name, p.details->>'address', p.details->>'area', array_to_string(p.tags, ' ')
    )), search_text) > 0)
        ORDER BY lower(p.name), p.id LIMIT 30
    ) p
    ), '[]'::JSONB)
    );
END
$$;

CREATE FUNCTION travel_planner.sync_all_trip_children_grants(p_trip UUID)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    a record;
BEGIN
    FOR a IN SELECT x.id FROM travel_planner.activities x JOIN account_platform.resources r ON r.id
        = x.id WHERE x.trip_id = p_trip AND r.deleted_at IS NULL LOOP
        PERFORM travel_planner.sync_child_grants_from_trip(p_trip, a.id);
    END LOOP;
    IF to_regclass('travel_planner.bookings') IS NOT NULL THEN
        FOR a IN EXECUTE 'SELECT id FROM travel_planner.bookings WHERE trip_id = $1'
            USING p_trip LOOP
            PERFORM travel_planner.sync_child_grants_from_trip(p_trip, a.id);
        END LOOP;
    END IF;
END
$_$;

CREATE FUNCTION travel_planner.sync_changes(h TEXT, actor UUID, trip UUID, previous JSONB)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    item record;
BEGIN
    FOR item IN SELECT a.id, r.version, l.id AS link, l.version AS binding, e.id AS event, e.version
        AS revision
    FROM travel_planner.activities a JOIN account_platform.resources r ON r.id = a.id
    JOIN couple_calendar.event_source_links l ON l.source_resource_id = a.id
    JOIN couple_calendar.events e ON e.id = l.event_id
    WHERE a.trip_id = trip AND l.purpose = 'calendar' AND l.scope = 'event'
        AND l.state = 'linked'
        AND previous ? a.id::TEXT AND a.start_at IS NOT NULL
        AND previous->(a.id::TEXT) IS DISTINCT FROM travel_planner.event_schedule(a)
        AND app_internal.can_read_resource(h, a.id) AND app_internal.can_read_resource(h, e.id)
        AND app_internal.can_manage_calendar_event(h, e.id)
    ORDER BY a.id LOOP
        BEGIN
            PERFORM travel_planner.change_source(h, actor, jsonb_build_object('op', 'source.push',
                'tripId', trip,
                'id', item.id, 'version', item.version, 'linkId', item.link, 'linkVersion', item.binding,
                'eventId', item.event, 'eventVersion', item.revision, 'confirmed', TRUE));
        EXCEPTION
            WHEN SQLSTATE '42501' OR SQLSTATE '40001' OR SQLSTATE '22023'
                OR undefined_function
                OR check_violation OR raise_exception OR connection_exception THEN
                UPDATE travel_planner.activities SET failed_sync_link = item.link
                    WHERE id = item.id;
            END;
        END LOOP;
    END
$$;

CREATE FUNCTION travel_planner.sync_child_grants_from_trip(p_trip UUID, p_child UUID)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    g record;
BEGIN
    UPDATE account_platform.resource_grants cg
    SET revoked_at = clock_timestamp()
    WHERE cg.resource_id = p_child AND cg.revoked_at IS NULL
        AND NOT EXISTS (
        SELECT FROM account_platform.resource_grants tg
        JOIN account_platform.couple_spaces s ON s.id = tg.space_id
        AND s.state = 'active'
        WHERE tg.resource_id = p_trip AND tg.revoked_at IS NULL
        AND tg.grantee_id = cg.grantee_id AND tg.role = cg.role
        AND tg.space_id = cg.space_id
    );
    FOR g IN
    SELECT tg.space_id, tg.grantee_id, tg.role, tg.granted_by
    FROM account_platform.resource_grants tg
    JOIN account_platform.couple_spaces s ON s.id = tg.space_id AND s.state = 'active'
    WHERE tg.resource_id = p_trip AND tg.revoked_at IS NULL
    LOOP
        INSERT INTO account_platform.resource_grants(
            id, resource_id, space_id, grantee_id, role, granted_by
        )
        SELECT gen_random_uuid(), p_child, g.space_id, g.grantee_id, g.role, g.granted_by
        WHERE NOT EXISTS (
            SELECT FROM account_platform.resource_grants existing
            WHERE existing.resource_id = p_child AND existing.grantee_id = g.grantee_id
            AND existing.role = g.role AND existing.space_id = g.space_id
            AND existing.revoked_at IS NULL
        );
    END LOOP;
END
$$;

CREATE FUNCTION travel_planner.expense_targets(h TEXT, trip UUID)
RETURNS SETOF UUID
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT travel_planner.expense_targets_0344(h, trip)
    UNION SELECT visit_id FROM travel_planner.visible_visits(h, trip)
$$;

CREATE FUNCTION travel_planner.trip_budget(h TEXT, trip UUID)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH actual AS MATERIALIZED (
        SELECT e.id, e.title, budget_savings.expense_net_amount(e.id) AS amount, e.currency, e.spent_on,
        r.owner_id = app_internal.session_actor(h) AS mine,
        array_agg(s.source_id ORDER BY s.source_id) sources
        FROM budget_savings.expense_sources s JOIN budget_savings.expenses e ON e.id = s.expense_id
        JOIN account_platform.resources r ON r.id = e.id
        WHERE s.source_id IN (SELECT travel_planner.expense_targets(h, trip))
        AND e.status = 'confirmed' AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, e.id)
        GROUP BY e.id, r.owner_id
    ), planned AS (SELECT * FROM travel_planner.budget_lines WHERE trip_id = trip),
        summary AS (
        SELECT currency, COALESCE(sum(plan), 0) AS planned, COALESCE(sum(spent), 0) AS spent
        FROM (SELECT currency, amount AS plan, 0 AS spent FROM planned
        UNION ALL SELECT currency, 0, amount FROM actual) amounts GROUP BY currency
    )
    SELECT jsonb_build_object(
        'planned', COALESCE((SELECT jsonb_agg(to_jsonb(p) || jsonb_build_object('amount', p.amount::TEXT)
        ORDER BY category) FROM planned p), '[]'),
        'actual', COALESCE((SELECT jsonb_agg(to_jsonb(a) || jsonb_build_object('amount', a.amount::TEXT)
        ORDER BY spent_on, id) FROM actual a), '[]'),
        'totals', COALESCE((SELECT jsonb_agg(jsonb_build_object('currency', currency, 'planned',
        planned::TEXT,
        'spent', spent::TEXT, 'remaining', (planned-spent)::TEXT) ORDER BY currency)
        FROM summary), '[]')
    ) WHERE app_internal.can_read_resource(h, trip)
$$;
