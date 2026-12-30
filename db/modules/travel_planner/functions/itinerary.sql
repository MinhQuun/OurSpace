-- Travel Planner / Itinerary

CREATE FUNCTION travel_planner.activity_card_0342(h TEXT, a travel_planner.activities)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', a.id,
        'version', r.version,
        'tripId', a.trip_id,
        'dayId', a.day_id,
        'position', a.position,
        'title', a.title,
        'activityType', a.activity_type,
        'status', a.status,
        'timeZone', a.time_zone,
        'startLocal', to_char(a.start_local, 'YYYY-MM-DD"T"HH24:MI'),
        'startAt', a.start_at,
        'startOffsetMinutes', a.start_offset_minutes,
        'endLocal', to_char(a.end_local, 'YYYY-MM-DD"T"HH24:MI'),
        'endAt', a.end_at,
        'endOffsetMinutes', a.end_offset_minutes,
        'durationMinutes', a.duration_minutes,
        'notes', a.notes,
        'estimatedCost', a.estimated_cost,
        'estimatedCurrency', a.estimated_currency,
        'actualTimeNote', a.actual_time_note,
        'completionNote', a.completion_note,
        'participants', a.participants,
        'createdAt', a.created_at,
        'updatedAt', a.updated_at,
        'place', CASE
        WHEN a.place_id IS NULL THEN NULL
        WHEN app_internal.can_read_resource(h, a.place_id) THEN (
        SELECT jsonb_build_object(
        'id', p.id,
        'name', p.name,
        'categories', p.categories,
        'address', COALESCE(p.details->>'address', ''),
        'area', COALESCE(p.details->>'area', ''),
        'coordinates', COALESCE(p.details->>'coordinates', ''),
        'mapUrl', COALESCE(p.details->>'map', ''),
        'archived', p.is_archived
    )
        FROM food_places.places p
        JOIN account_platform.resources pr ON pr.id = p.id
        WHERE p.id = a.place_id AND pr.deleted_at IS NULL
    )
        ELSE jsonb_build_object('unavailable', TRUE)
        END,
        'calendarLink', (
        SELECT jsonb_build_object(
        'linkId', l.id,
        'eventId', l.event_id,
        'state', l.state,
        'linkVersion', l.version,
        'event', CASE WHEN app_internal.can_read_resource(h, e.id) THEN jsonb_build_object(
        'id', e.id,
        'version', e.version,
        'title', e.title,
        'status', e.status,
        'isAllDay', e.is_all_day,
        'startDate', e.start_date,
        'endDate', e.end_date,
        'timeZone', e.time_zone,
        'startLocal', to_char(e.start_local, 'YYYY-MM-DD"T"HH24:MI'),
        'endLocal', to_char(e.end_local, 'YYYY-MM-DD"T"HH24:MI'),
        'review', app_internal.calendar_source_review(h, e.id, l.id)
    ) ELSE jsonb_build_object('unavailable', TRUE) END
    )
        FROM couple_calendar.event_source_links l
        JOIN couple_calendar.events e ON e.id = l.event_id
        WHERE l.source_resource_id = a.id AND l.purpose = 'calendar'
        AND l.scope = 'event'
        AND app_internal.can_read_resource(h, e.id)
        AND l.state IN ('linked', 'pending_sync', 'conflict')
        ORDER BY l.created_at DESC LIMIT 1
    )
    )
    FROM account_platform.resources r
    WHERE r.id = a.id
$$;

CREATE FUNCTION travel_planner.add_place_stop(h TEXT, trip UUID, place UUID, note TEXT)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    trip_owner UUID;
    result UUID;
    pos INTEGER;
    act_id UUID;
    act_pos INTEGER;
BEGIN
    PERFORM travel_planner.require_trip_access(h, trip, 'edit');
    IF EXISTS (SELECT FROM travel_planner.trips WHERE id = trip AND (status = 'cancelled'
        OR is_archived)) THEN
        RAISE EXCEPTION 'trip unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT r.owner_id INTO trip_owner
    FROM account_platform.resources r JOIN travel_planner.trips t ON t.id = r.id
    WHERE r.id = trip AND r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
    FOR UPDATE OF r;
    IF NOT FOUND OR NOT app_internal.can_read_resource(h, trip) OR NOT EXISTS (
        SELECT FROM account_platform.resources r WHERE r.id = trip
        AND (
        r.owner_id = actor OR EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = trip AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL
    )
    )
    ) OR NOT EXISTS (
        SELECT FROM account_platform.resources r JOIN food_places.places p ON p.id = r.id
        WHERE r.id = place AND r.module = 'M03' AND r.kind = 'place'
        AND r.deleted_at IS NULL
        AND NOT p.is_archived AND app_internal.can_read_resource(h, r.id)
    ) THEN
        RAISE EXCEPTION 'trip or place unavailable' USING ERRCODE = '42501';
    END IF;

    SELECT COALESCE(max(position), 0) + 1 INTO pos
    FROM travel_planner.trip_stops WHERE trip_id = trip;
    INSERT INTO travel_planner.trip_stops(trip_id, place_id, position, notes)
    VALUES (trip, place, pos, COALESCE(note, ''))
    RETURNING id INTO result;

    -- Also create an Unscheduled M04 Activity referencing the same Place ID (never creates a Visit).
    -- Keep the title independent of the Place even after a future revoke.
    SELECT COALESCE(max(position), 0) + 1 INTO act_pos
    FROM travel_planner.activities WHERE trip_id = trip AND day_id IS NULL;
    act_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id)
    VALUES (act_id, 'M04', 'activity', trip_owner);
    INSERT INTO travel_planner.activities(
        id, trip_id, day_id, position, title, activity_type, status,
        place_id, legacy_stop_id, notes, created_by
    ) VALUES (
        act_id, trip, NULL, act_pos, 'Điểm dừng',
        'place_visit', 'planned', place, result, COALESCE(note, ''), actor
    );
    PERFORM travel_planner.sync_child_grants_from_trip(trip, act_id);
    UPDATE account_platform.resources SET version = version + 1 WHERE id = trip;
    RETURN result;
END
$$;

CREATE FUNCTION travel_planner.change_itinerary(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    trip_id_val UUID := NULLIF(q->>'tripId', '')::UUID;
    act_id UUID := NULLIF(q->>'id', '')::UUID;
    day_val UUID := NULLIF(q->>'dayId', '')::UUID;
    existing travel_planner.activities%ROWTYPE;
    new_id UUID;
    next_pos INTEGER;
    ids JSONB;
    elem TEXT;
    idx INTEGER := 0;
    trip_res account_platform.resources%ROWTYPE;
BEGIN
    PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
    IF EXISTS (SELECT FROM travel_planner.trips WHERE id = trip_id_val
        AND (status = 'cancelled' OR is_archived)) THEN
        RAISE EXCEPTION 'trip conflict' USING ERRCODE = '40001';
    END IF;
    IF act_id IS NOT NULL AND NOT EXISTS (
        SELECT FROM travel_planner.activities a JOIN account_platform.resources r ON r.id = a.id
        WHERE a.id = act_id AND a.trip_id = trip_id_val AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(h, a.id)
    ) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF op IN ('activity.move', 'activity.status', 'activity.delete')
        AND NOT EXISTS (
        SELECT FROM account_platform.resources WHERE id = act_id AND version = (q->>'version')::BIGINT
    ) THEN
        RAISE EXCEPTION 'activity conflict' USING ERRCODE = '40001';
    END IF;
    IF op = 'activity.save' THEN
        RETURN travel_planner.save_activity(h, actor, q);
    END IF;

    IF op = 'activity.move' THEN
        PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
        SELECT * INTO existing FROM travel_planner.activities
        WHERE id = act_id AND trip_id = trip_id_val FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF day_val IS NOT NULL AND NOT EXISTS (
            SELECT FROM travel_planner.trip_days WHERE id = day_val
            AND trip_id = trip_id_val
        ) THEN
            RAISE EXCEPTION 'invalid day' USING ERRCODE = '22023';
        END IF;
        SELECT COALESCE(max(position), 0) + 1 INTO next_pos
        FROM travel_planner.activities WHERE trip_id = trip_id_val
            AND day_id IS NOT DISTINCT FROM day_val;
        UPDATE travel_planner.activities
        SET day_id = day_val, position = next_pos, updated_at = clock_timestamp()
        WHERE id = act_id;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = act_id;
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = trip_id_val;
        PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.move',
            CASE WHEN day_val IS NULL THEN 'Chuyển hoạt động sang Unscheduled: ' || existing.title
            ELSE 'Chuyển ngày hoạt động: ' || existing.title END,
            jsonb_build_object('activityId', act_id, 'dayId', day_val));
        RETURN act_id;
    END IF;

    IF op = 'activity.reorder' THEN
        PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
        ids := q->'ids';
        IF jsonb_typeof(ids) <> 'array' THEN
            RAISE EXCEPTION 'invalid ids' USING ERRCODE = '22023';
        END IF;
        IF jsonb_typeof(ids) IS DISTINCT FROM 'array' OR jsonb_array_length(ids) = 0
            OR (SELECT count(DISTINCT value::UUID) FROM jsonb_array_elements_text(ids)) <>
            jsonb_array_length(ids)
            OR jsonb_array_length(ids) <> (SELECT count(*) FROM travel_planner.activities a
            WHERE a.trip_id = trip_id_val AND a.day_id IS NOT DISTINCT
            FROM day_val
            AND ids ? a.id::TEXT AND app_internal.can_read_resource(h, a.id)) THEN
            RAISE EXCEPTION 'invalid order' USING ERRCODE = '22023';
        END IF;
        IF (SELECT jsonb_agg(a.id ORDER BY a.position, a.id) FROM travel_planner.activities a
            WHERE a.trip_id = trip_id_val AND a.day_id IS NOT DISTINCT
            FROM day_val AND ids ? a.id::TEXT)
        IS DISTINCT FROM q->'baseOrder' THEN
            RAISE EXCEPTION 'order conflict' USING ERRCODE = '40001';
        END IF;
        -- Deterministic serialization under trip lock prevents lost items or divergent orders
        FOR elem IN SELECT jsonb_array_elements_text(ids) LOOP
            idx := idx + 1;
            UPDATE travel_planner.activities SET position = idx, updated_at = clock_timestamp()
            WHERE id = elem::UUID AND trip_id = trip_id_val AND day_id IS NOT DISTINCT
                FROM day_val;
        END LOOP;
        -- Append any newly-added concurrent item not in client's snapshot so nothing is lost
        FOR existing IN
        SELECT * FROM travel_planner.activities
        WHERE trip_id = trip_id_val AND day_id IS NOT DISTINCT FROM day_val
            AND id::TEXT NOT IN (SELECT jsonb_array_elements_text(ids))
        ORDER BY position, created_at, id
        LOOP
            idx := idx + 1;
            UPDATE travel_planner.activities SET position = idx WHERE id = existing.id;
        END LOOP;
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = trip_id_val;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = trip_id_val;
        RETURN trip_id_val;
    END IF;

    IF op = 'activity.duplicate' THEN
        trip_res := travel_planner.require_trip_access(h, trip_id_val, 'edit');
        SELECT * INTO existing FROM travel_planner.activities
        WHERE id = act_id AND trip_id = trip_id_val;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT COALESCE(max(position), 0) + 1 INTO next_pos
        FROM travel_planner.activities
        WHERE trip_id = trip_id_val AND day_id IS NOT DISTINCT FROM existing.day_id;
        new_id := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
        VALUES (new_id, 'M04', 'activity', trip_res.owner_id);
        -- Duplicate never copies completed status, actual visits, bookings, events or expenses
        INSERT INTO travel_planner.activities(
            id, trip_id, day_id, position, title, activity_type, status,
            place_id, notes, estimated_cost, estimated_currency, created_by
        ) VALUES (
            new_id, trip_id_val, existing.day_id, next_pos,
            LEFT(existing.title || ' (Bản sao)', 200),
            existing.activity_type, 'planned',
            CASE WHEN existing.place_id IS NOT NULL AND app_internal.can_read_resource(h, existing.place_id)
            THEN existing.place_id END,
            existing.notes, existing.estimated_cost, existing.estimated_currency, actor
        );
        PERFORM travel_planner.sync_child_grants_from_trip(trip_id_val, new_id);
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = trip_id_val;
        RETURN new_id;
    END IF;

    IF op = 'activity.status' THEN
        PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
        IF q->>'status' NOT IN ('idea', 'planned', 'confirmed', 'in_progress', 'completed',
            'skipped', 'cancelled') THEN
            RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
        END IF;
        UPDATE travel_planner.activities
        SET status = q->>'status',
            actual_time_note = COALESCE(q->>'actualTimeNote', actual_time_note),
            completion_note = COALESCE(q->>'completionNote', completion_note),
            updated_at = clock_timestamp()
        WHERE id = act_id AND trip_id = trip_id_val
        RETURNING * INTO existing;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = act_id;
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = trip_id_val;
        PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.status',
            'Trạng thái hoạt động "' || existing.title || '" → ' || (q->>'status'),
            jsonb_build_object('activityId', act_id, 'status', q->>'status', 'visitAutoCreated',
            FALSE));
        RETURN act_id;
    END IF;

    IF op = 'activity.delete' THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
        SELECT * INTO existing FROM travel_planner.activities
        WHERE id = act_id AND trip_id = trip_id_val FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        -- Soft-delete resource without cascading M03 Place, M02 Media, M05 Event or M07 Expense
        UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
        WHERE resource_id = act_id AND revoked_at IS NULL;
        UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version + 1
        WHERE id = act_id;
        -- Keep the original row for recovery, hidden by resource ACL.
        UPDATE account_platform.resources SET version = version+1 WHERE id = trip_id_val;
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = trip_id_val;
        PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.delete',
            'Xóa hoạt động: ' || existing.title || ' (giữ nguyên Place/Media/Event/Expense nguồn)');
        RETURN trip_id_val;
    END IF;

    RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION travel_planner.event_schedule(a travel_planner.activities)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE WHEN a.start_at IS NOT NULL THEN jsonb_build_array(FALSE, a.start_local::DATE, NULL,
        a.time_zone, a.start_local, a.start_at, a.start_offset_minutes, a.end_local, a.end_at, a.end_offset_minutes)
        END
$$;

CREATE FUNCTION travel_planner.read_itinerary(h TEXT, p_trip UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    days_json JSONB;
    acts_json JSONB;
    overlaps_json JSONB;
BEGIN
    IF p_trip IS NULL OR NOT app_internal.can_read_resource(h, p_trip) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', d.id,
        'dayIndex', d.day_index,
        'calendarDate', d.calendar_date,
        'title', d.title,
        'notes', d.notes,
        'timeZone', d.time_zone
    ) ORDER BY d.day_index), '[]'::JSONB)
    INTO days_json
    FROM travel_planner.trip_days d WHERE d.trip_id = p_trip;

    SELECT COALESCE(jsonb_agg(
        travel_planner.activity_card(h, a)
        ORDER BY (SELECT day_index FROM travel_planner.trip_days WHERE id = a.day_id) NULLS LAST, a.position
        ASC, a.id ASC
    ), '[]'::JSONB)
    INTO acts_json
    FROM travel_planner.activities a
    JOIN account_platform.resources r ON r.id = a.id
    WHERE a.trip_id = p_trip AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, a.id);

    -- Detect overlapping timed activities without deleting or forbidding them (BR-M04-17 / AC-M04-19)
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'firstId', a1.id, 'firstTitle', a1.title,
        'secondId', a2.id, 'secondTitle', a2.title
    )), '[]'::JSONB)
    INTO overlaps_json
    FROM travel_planner.activities a1
    JOIN travel_planner.activities a2
    ON a1.trip_id = a2.trip_id
        AND a1.id < a2.id
        AND a1.status NOT IN ('cancelled', 'skipped')
        AND a2.status NOT IN ('cancelled', 'skipped')
        AND a1.start_at IS NOT NULL AND a2.start_at IS NOT NULL
        AND a1.end_at IS NOT NULL AND a2.end_at IS NOT NULL
        AND (a1.participants = '[]' OR a2.participants = '[]'
        OR EXISTS (SELECT FROM jsonb_array_elements_text(a1.participants) p
        WHERE a2.participants ? p.value))
        AND a1.start_at < a2.end_at AND a2.start_at < a1.end_at
    WHERE a1.trip_id = p_trip
        AND app_internal.can_read_resource(h, a1.id)
        AND app_internal.can_read_resource(h, a2.id);

    RETURN jsonb_build_object(
        'days', days_json,
        'activities', acts_json,
        'overlaps', overlaps_json
    );
END
$$;

CREATE FUNCTION travel_planner.reorder_destinations(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := NULLIF(q->>'id', '')::UUID;
    rev BIGINT := (q->>'version')::BIGINT;
    ids JSONB := q->'ids';
    elem TEXT;
    idx INTEGER := 0;
    dest record;
BEGIN
    IF target IS NULL OR rev IS NULL THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
    IF EXISTS (
        SELECT FROM travel_planner.trips
        WHERE id = target AND (status = 'cancelled' OR is_archived)
    ) THEN
        RAISE EXCEPTION 'trip conflict' USING ERRCODE = '40001';
    END IF;
    IF jsonb_typeof(ids) IS DISTINCT FROM 'array' OR jsonb_array_length(ids) = 0 THEN
        RAISE EXCEPTION 'invalid ids' USING ERRCODE = '22023';
    END IF;
    IF (SELECT count(DISTINCT value::UUID) FROM jsonb_array_elements_text(ids)) <>
        jsonb_array_length(ids)
        OR jsonb_array_length(ids) <> (
        SELECT count(*) FROM travel_planner.trip_destinations d
        WHERE d.trip_id = target AND ids ? d.id::TEXT
    ) THEN
        RAISE EXCEPTION 'invalid ids' USING ERRCODE = '22023';
    END IF;

    FOR elem IN SELECT jsonb_array_elements_text(ids) LOOP
        idx := idx + 1;
        UPDATE travel_planner.trip_destinations
        SET position = idx
        WHERE id = elem::UUID AND trip_id = target;
    END LOOP;

    FOR dest IN
    SELECT id FROM travel_planner.trip_destinations
    WHERE trip_id = target AND id::TEXT NOT IN (SELECT jsonb_array_elements_text(ids))
    ORDER BY position, id
    LOOP
        idx := idx + 1;
        UPDATE travel_planner.trip_destinations
        SET position = idx
        WHERE id = dest.id AND trip_id = target;
    END LOOP;

    UPDATE travel_planner.trips SET updated_at = clock_timestamp()
        WHERE id = target;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
    PERFORM travel_planner.log_history(target, actor, 'destination.reorder',
        'Sắp xếp lại thứ tự điểm đến');
    RETURN target;
END
$$;

CREATE FUNCTION travel_planner.save_activity(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    trip_id_val UUID := NULLIF(q->>'tripId', '')::UUID;
    act_id UUID := NULLIF(q->>'id', '')::UUID;
    day_val UUID := NULLIF(q->>'dayId', '')::UUID;
    place_val UUID := NULLIF(q->>'placeId', '')::UUID;
    title_val TEXT := btrim(COALESCE(q->>'title', ''));
    type_val TEXT := COALESCE(NULLIF(q->>'activityType', ''), 'custom');
    status_val TEXT := COALESCE(NULLIF(q->>'status', ''), 'planned');
    notes_val TEXT := COALESCE(q->>'notes', '');
    cost_val NUMERIC := CASE WHEN q ? 'estimatedCost' AND NULLIF(q->>'estimatedCost', '') IS NOT
        NULL
    THEN (q->>'estimatedCost')::NUMERIC END;
    curr_val TEXT := NULLIF(upper(btrim(COALESCE(q->>'estimatedCurrency', ''))), '');
    sched JSONB := q->'schedule';
    t_zone TEXT;
    s_local TIMESTAMP;
    s_at TIMESTAMPTZ;
    s_off SMALLINT;
    e_local TIMESTAMP;
    e_at TIMESTAMPTZ;
    e_off SMALLINT;
    trip_res account_platform.resources%ROWTYPE;
    trip_shared BOOLEAN;
    place_shared BOOLEAN;
    existing travel_planner.activities%ROWTYPE;
    base JSONB := q->'base';
    conflicts TEXT[] := '{}';
    next_title TEXT;
    next_notes TEXT;
    next_type TEXT;
    next_pos INTEGER;
BEGIN
    IF length(title_val) = 0 OR length(title_val) > 200 OR title_val !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'invalid activity title' USING ERRCODE = '22023';
    END IF;
    IF type_val NOT IN ('place_visit', 'food', 'transport', 'accommodation', 'entertainment',
        'shopping', 'free_time', 'custom') THEN
        RAISE EXCEPTION 'invalid activity type' USING ERRCODE = '22023';
    END IF;
    IF status_val NOT IN ('idea', 'planned', 'confirmed', 'in_progress', 'completed', 'skipped',
        'cancelled') THEN
        RAISE EXCEPTION 'invalid activity status' USING ERRCODE = '22023';
    END IF;
    IF curr_val IS NOT NULL AND curr_val !~ '^[A-Z]{3}$' THEN
        RAISE EXCEPTION 'invalid currency' USING ERRCODE = '22023';
    END IF;
    IF q ? 'participants' AND (jsonb_typeof(q->'participants') IS DISTINCT
        FROM 'array'
        OR EXISTS (SELECT FROM jsonb_array_elements_text(q->'participants') p
        WHERE p.value IS NULL OR p.value NOT IN ('owner', 'partner'))) THEN
        RAISE EXCEPTION 'invalid participants' USING ERRCODE = '22023';
    END IF;
    IF cost_val IS NOT NULL AND (cost_val < 0 OR curr_val IS NULL OR cost_val::TEXT = 'NaN') THEN
        RAISE EXCEPTION 'invalid estimated cost' USING ERRCODE = '22023';
    END IF;

    IF sched IS NOT NULL AND sched <> 'null'::JSONB THEN
        IF sched->0 IS DISTINCT FROM 'false'::JSONB OR app_internal.valid_calendar_schedule(sched)
            IS NOT TRUE THEN
            RAISE EXCEPTION 'invalid activity time' USING ERRCODE = '22023';
        END IF;
        t_zone := sched->>3;
        s_local := NULLIF(sched->>4, '')::TIMESTAMP;
        s_at := NULLIF(sched->>5, '')::TIMESTAMPTZ;
        s_off := NULLIF(sched->>6, '')::SMALLINT;
        e_local := NULLIF(sched->>7, '')::TIMESTAMP;
        e_at := NULLIF(sched->>8, '')::TIMESTAMPTZ;
        e_off := NULLIF(sched->>9, '')::SMALLINT;
    ELSIF NULLIF(q->>'timeZone', '') IS NOT NULL THEN
        IF NOT travel_planner.validate_timezone(q->>'timeZone') THEN
            RAISE EXCEPTION 'invalid timezone' USING ERRCODE = '22023';
        END IF;
        t_zone := q->>'timeZone';
    END IF;

    trip_res := travel_planner.require_trip_access(h, trip_id_val, 'edit');
    IF day_val IS NOT NULL AND NOT EXISTS (
        SELECT FROM travel_planner.trip_days WHERE id = day_val AND trip_id = trip_id_val
    ) THEN
        RAISE EXCEPTION 'invalid day' USING ERRCODE = '22023';
    END IF;

    IF place_val IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT FROM food_places.places p JOIN account_platform.resources pr ON pr.id = p.id
            WHERE p.id = place_val AND pr.module = 'M03' AND pr.kind = 'place'
            AND pr.deleted_at IS NULL AND app_internal.can_read_resource(h, p.id)
        ) THEN
            RAISE EXCEPTION 'place unavailable' USING ERRCODE = '42501';
        END IF;
        SELECT EXISTS (
            SELECT FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
            WHERE g.resource_id = trip_id_val AND g.revoked_at IS NULL
        ) INTO trip_shared;
        SELECT EXISTS (
            SELECT FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
            WHERE g.resource_id = place_val AND g.revoked_at IS NULL
        ) INTO place_shared;
        IF trip_shared AND NOT place_shared AND q->'confirmPrivatePlace' IS DISTINCT
            FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'private place confirmation required' USING ERRCODE = '22023';
        END IF;
    END IF;

    IF act_id IS NULL THEN
        act_id := gen_random_uuid();
        SELECT COALESCE(max(position), 0) + 1 INTO next_pos
        FROM travel_planner.activities
        WHERE trip_id = trip_id_val AND day_id IS NOT DISTINCT FROM day_val;
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
        VALUES (act_id, 'M04', 'activity', trip_res.owner_id);
        INSERT INTO travel_planner.activities(
            id, trip_id, day_id, position, title, activity_type, status,
            time_zone, start_local, start_at, start_offset_minutes,
            end_local, end_at, end_offset_minutes, place_id, notes,
            estimated_cost, estimated_currency, created_by, participants, duration_minutes
        ) VALUES (
            act_id, trip_id_val, day_val, next_pos, title_val, type_val, status_val,
            t_zone, s_local, s_at, s_off, e_local, e_at, e_off, place_val, notes_val,
            cost_val, curr_val, actor, COALESCE(q->'participants', '[]'::JSONB), (q->>
            'durationMinutes')::INT
        );
        PERFORM travel_planner.sync_child_grants_from_trip(trip_id_val, act_id);
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = trip_id_val;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = trip_id_val;
        PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.create',
            'Thêm hoạt động: ' || title_val, jsonb_build_object('activityId', act_id));
        RETURN act_id;
    END IF;

    -- Update existing activity with field-level merge (D18)
    SELECT * INTO existing FROM travel_planner.activities
    WHERE id = act_id AND trip_id = trip_id_val FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = act_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    IF base IS NOT NULL AND jsonb_typeof(base) = 'object' THEN
        IF q ? 'title' AND title_val IS DISTINCT FROM btrim(COALESCE(base->>'title', '')) THEN
            IF existing.title IS DISTINCT FROM btrim(COALESCE(base->>'title', ''))
                AND existing.title IS DISTINCT FROM title_val THEN
                conflicts := array_append(conflicts, 'title');
            ELSE
                next_title := title_val;
            END IF;
        ELSE
            next_title := existing.title;
        END IF;

        IF q ? 'notes' AND notes_val IS DISTINCT FROM COALESCE(base->>'notes', '') THEN
            IF existing.notes IS DISTINCT FROM COALESCE(base->>'notes', '')
                AND existing.notes IS DISTINCT FROM notes_val THEN
                conflicts := array_append(conflicts, 'notes');
            ELSE
                next_notes := notes_val;
            END IF;
        ELSE
            next_notes := existing.notes;
        END IF;

        IF q ? 'activityType' AND type_val IS DISTINCT FROM COALESCE(base->>'activityType', existing.activity_type)
            THEN
            IF existing.activity_type IS DISTINCT FROM COALESCE(base->>'activityType', existing.activity_type)
                AND existing.activity_type IS DISTINCT FROM type_val THEN
                conflicts := array_append(conflicts, 'activityType');
            ELSE
                next_type := type_val;
            END IF;
        ELSE
            next_type := existing.activity_type;
        END IF;

        -- Compare only fields in the patch. Time and offset form a single unit.
        IF (q ? 'schedule' OR q ? 'clearTime') AND (
            to_char(existing.start_local, 'YYYY-MM-DD"T"HH24:MI') IS DISTINCT
            FROM base->>'startLocal'
            OR to_char(existing.end_local, 'YYYY-MM-DD"T"HH24:MI') IS DISTINCT
            FROM base->>'endLocal'
            OR existing.time_zone IS DISTINCT FROM base->>'timeZone'
            OR existing.start_offset_minutes IS DISTINCT FROM (base->>'startOffsetMinutes')::INT
            OR existing.end_offset_minutes IS DISTINCT FROM (base->>'endOffsetMinutes')::INT
        ) THEN
            conflicts := array_append(conflicts, 'time');
        END IF;
        IF (q ? 'dayId' AND existing.day_id IS DISTINCT FROM (base->>'dayId')::UUID)
            OR (q ? 'placeId' AND existing.place_id IS DISTINCT FROM (base->'place'->>'id')::UUID)
            OR (q ? 'estimatedCost' AND existing.estimated_cost IS DISTINCT
            FROM (base->>'estimatedCost')::NUMERIC)
            OR (q ? 'estimatedCurrency' AND existing.estimated_currency IS DISTINCT
            FROM base->>'estimatedCurrency')
            OR (q ? 'participants' AND existing.participants IS DISTINCT
            FROM base->'participants')
            OR (q ? 'durationMinutes' AND existing.duration_minutes IS DISTINCT
            FROM (base->>'durationMinutes')::INTEGER)
            OR (q ? 'completionNote' AND existing.completion_note IS DISTINCT
            FROM base->>'completionNote')
            OR (q ? 'actualTimeNote' AND existing.actual_time_note IS DISTINCT
            FROM base->>'actualTimeNote')
        THEN
            conflicts := array_append(conflicts, 'details');
        END IF;

        IF cardinality(conflicts) > 0 THEN
            RAISE EXCEPTION 'activity conflict: %', array_to_string(conflicts, ',')
                USING ERRCODE = '40001';
        END IF;
    ELSE
        RAISE EXCEPTION 'missing edit base' USING ERRCODE = '40001';
    END IF;

    IF q ? 'dayId' AND existing.day_id IS DISTINCT FROM day_val THEN
        SELECT COALESCE(max(position), 0)+1 INTO next_pos FROM travel_planner.activities
        WHERE trip_id = trip_id_val AND day_id IS NOT DISTINCT FROM day_val;
    END IF;

    UPDATE travel_planner.activities SET
    position = COALESCE(next_pos, existing.position),
        participants = COALESCE(q->'participants', existing.participants),
        duration_minutes = CASE WHEN q ? 'durationMinutes' THEN (q->>'durationMinutes')::INTEGER
        ELSE existing.duration_minutes END,
        actual_time_note = COALESCE(q->>'actualTimeNote', existing.actual_time_note),
        completion_note = COALESCE(q->>'completionNote', existing.completion_note),
        title = next_title,
        notes = next_notes,
        activity_type = next_type,
        day_id = CASE WHEN q ? 'dayId' THEN day_val ELSE existing.day_id END,
        place_id = CASE WHEN q ? 'placeId' THEN place_val ELSE existing.place_id END,
        time_zone = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN t_zone
        ELSE existing.time_zone END,
        start_local = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN s_local
        ELSE existing.start_local END,
        start_at = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN s_at
        ELSE existing.start_at END,
        start_offset_minutes = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN s_off
        ELSE existing.start_offset_minutes END,
        end_local = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN e_local
        ELSE existing.end_local END,
        end_at = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN e_at
        ELSE existing.end_at END,
        end_offset_minutes = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN e_off
        ELSE existing.end_offset_minutes END,
        estimated_cost = CASE WHEN q ? 'estimatedCost' THEN cost_val
        ELSE existing.estimated_cost END,
        estimated_currency = CASE WHEN q ? 'estimatedCurrency' THEN curr_val
        ELSE existing.estimated_currency END,
        updated_at = clock_timestamp()
    WHERE id = act_id;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = act_id;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp()
        WHERE id = trip_id_val;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = trip_id_val;
    PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.update',
        'Cập nhật hoạt động: ' || next_title, jsonb_build_object('activityId', act_id));
    RETURN act_id;
END
$_$;

CREATE FUNCTION travel_planner.shift_day()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    a travel_planner.activities%ROWTYPE;
    start_utc TIMESTAMPTZ;
    end_utc TIMESTAMPTZ;
    delta INTERVAL := (NEW.calendar_date-OLD.calendar_date)*INTERVAL '1 day';
BEGIN
    IF delta IS NULL OR delta = INTERVAL '0' THEN
        RETURN NEW;
    END IF;
    FOR a IN SELECT * FROM travel_planner.activities WHERE day_id = NEW.id
        AND start_local IS NOT NULL
        AND status NOT IN ('completed', 'cancelled', 'skipped') FOR UPDATE LOOP
        a.start_local := a.start_local+delta;
        a.end_local := a.end_local+delta;
        start_utc := travel_planner.shift_instant(a.start_local, a.time_zone);
        end_utc := travel_planner.shift_instant(a.end_local, a.time_zone);
        UPDATE travel_planner.activities SET start_local = a.start_local, end_local = a.end_local,
            start_at = start_utc, end_at = end_utc,
            start_offset_minutes = extract(epoch FROM (a.start_local-(start_utc AT TIME ZONE 'UTC')))
            /60,
            end_offset_minutes = extract(epoch FROM (a.end_local-(end_utc AT TIME ZONE 'UTC')))/60,
            updated_at = clock_timestamp() WHERE id = a.id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = a.id;
    END LOOP;
    RETURN NEW;
END
$$;

CREATE FUNCTION travel_planner.shift_instant(wall TIMESTAMP WITHOUT TIME ZONE, ZONE TEXT)
RETURNS TIMESTAMP WITH TIME ZONE
LANGUAGE plpgsql STABLE STRICT
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    instant TIMESTAMPTZ := wall AT TIME ZONE ZONE;
BEGIN
    IF instant AT TIME ZONE ZONE <> wall OR EXISTS (
        SELECT FROM (VALUES (-1), (1)) d(n)
        WHERE (instant+d.n*INTERVAL '1 day') AT TIME ZONE ZONE <> wall+d.n*INTERVAL '1 day'
        AND ((instant+(wall+d.n*INTERVAL '1 day'-((instant+d.n*INTERVAL '1 day') AT TIME ZONE ZONE)))
        AT TIME ZONE ZONE) = wall
    ) THEN
        RAISE EXCEPTION 'invalid DST shift' USING ERRCODE = '22023';
    END IF;
    RETURN instant;
END
$$;

CREATE FUNCTION travel_planner.trip_reschedule_preview_0341(
    h TEXT,
    p_trip UUID,
    p_new_start DATE,
    p_new_end DATE
)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    t travel_planner.trips%ROWTYPE;
    day_offset INTEGER := 0;
    days_affected INTEGER := 0;
    days_out_of_range INTEGER := 0;
    activities_count INTEGER := 0;
    calendar_links_count INTEGER := 0;
    transport_count INTEGER := 0;
    stays_count INTEGER := 0;
    confirmed_bookings JSONB := '[]'::JSONB;
    checklist_due_count INTEGER := 0;
BEGIN
    IF NOT app_internal.can_read_resource(h, p_trip) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO t FROM travel_planner.trips WHERE id = p_trip;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF p_new_start IS NOT NULL AND p_new_end IS NOT NULL AND p_new_end < p_new_start THEN
        RAISE EXCEPTION 'invalid date range' USING ERRCODE = '22023';
    END IF;
    IF t.start_date IS NOT NULL AND p_new_start IS NOT NULL THEN
        day_offset := (p_new_start - t.start_date);
    END IF;
    SELECT count(*)::INT INTO days_affected
    FROM travel_planner.trip_days WHERE trip_id = p_trip AND calendar_date IS NOT NULL;
    IF p_new_start IS NOT NULL AND p_new_end IS NOT NULL THEN
        SELECT count(*)::INT INTO days_out_of_range
        FROM travel_planner.trip_days
        WHERE trip_id = p_trip AND calendar_date IS NOT NULL
            AND (calendar_date + day_offset < p_new_start OR calendar_date + day_offset > p_new_end);
    END IF;

    IF to_regclass('travel_planner.activities') IS NOT NULL THEN
        EXECUTE
            $q$
      SELECT count(*)::int FROM travel_planner.activities a
      WHERE a.trip_id = $1 AND a.day_id IS NOT NULL
        AND app_internal.can_read_resource($2, a.id)
    $q$
            INTO activities_count USING p_trip, h;
        EXECUTE
            $q$
      SELECT count(*)::int FROM couple_calendar.event_source_links l
      JOIN travel_planner.activities a ON a.id = l.source_resource_id
      WHERE a.trip_id = $1 AND l.purpose = 'calendar'
        AND l.state IN ('linked','pending_sync','conflict')
        AND app_internal.can_read_resource($2, a.id)
    $q$
            INTO calendar_links_count USING p_trip, h;
    END IF;
    IF to_regclass('travel_planner.transport_legs') IS NOT NULL THEN
        EXECUTE
            $q$
      SELECT count(*)::int FROM travel_planner.transport_legs
      WHERE trip_id = $1 AND status <> 'cancelled'
    $q$
            INTO transport_count USING p_trip;
    END IF;
    IF to_regclass('travel_planner.accommodation_stays') IS NOT NULL THEN
        EXECUTE
            $q$
      SELECT count(*)::int FROM travel_planner.accommodation_stays
      WHERE trip_id = $1 AND status <> 'cancelled'
    $q$
            INTO stays_count USING p_trip;
    END IF;
    IF to_regclass('travel_planner.bookings') IS NOT NULL THEN
        EXECUTE
            $q$
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', b.id, 'title', b.title, 'status', b.status, 'provider', b.provider
      ) ORDER BY b.title, b.id), '[]'::jsonb)
      FROM travel_planner.bookings b
      WHERE b.trip_id = $1 AND b.status IN ('booked','confirmed')
        AND app_internal.can_read_resource($2, b.id)
    $q$
            INTO confirmed_bookings USING p_trip, h;
    END IF;
    IF to_regclass('travel_planner.checklist_items') IS NOT NULL THEN
        EXECUTE
            $q$
      SELECT count(*)::int FROM travel_planner.checklist_items i
      JOIN travel_planner.checklists c ON c.id = i.checklist_id
      WHERE c.trip_id = $1 AND i.due_date IS NOT NULL AND NOT i.is_deleted
    $q$
            INTO checklist_due_count USING p_trip;
    END IF;

    RETURN jsonb_build_object(
        'tripId', p_trip,
        'oldStartDate', t.start_date,
        'oldEndDate', t.end_date,
        'newStartDate', p_new_start,
        'newEndDate', p_new_end,
        'dayOffset', day_offset,
        'daysAffected', days_affected,
        'daysOutOfRange', days_out_of_range,
        'activitiesCount', activities_count,
        'calendarLinksCount', calendar_links_count,
        'transportCount', transport_count,
        'staysCount', stays_count,
        'confirmedBookings', confirmed_bookings,
        'checklistDueCount', checklist_due_count,
        'warning', CASE
        WHEN jsonb_array_length(confirmed_bookings) > 0
        THEN
        'Booking/vé/phòng đã xác nhận không tự đổi với nhà cung cấp. Vui lòng kiểm tra và đổi thủ công.'
        ELSE 'Thay đổi ngày chuyến đi không tự đổi bất kỳ dịch vụ bên ngoài nào.'
        END
    );
END
$_$;

CREATE FUNCTION travel_planner.validate_timezone(tz TEXT)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name = tz);
$$;

CREATE FUNCTION travel_planner.activity_card(h TEXT, a travel_planner.activities)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT travel_planner.activity_card_0342(h, a) || jsonb_build_object(
        'visits', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', visit_id, 'date', visited_on,
        'mine', mine))
        FROM travel_planner.visible_visits(h, a.trip_id) WHERE activity_id = a.id), '[]'),
        'syncFailed', EXISTS (SELECT FROM couple_calendar.event_source_links l
        WHERE l.id = a.failed_sync_link
        AND l.source_resource_id = a.id AND l.state = 'linked' AND app_internal.can_read_resource(h,
        l.event_id)),
        'needsSync', EXISTS (SELECT FROM couple_calendar.event_source_links l
        JOIN couple_calendar.events e ON e.id = l.event_id
        WHERE l.source_resource_id = a.id AND l.purpose = 'calendar'
        AND l.scope = 'event'
        AND l.state IN ('linked', 'pending_sync', 'conflict') AND app_internal.can_read_resource(h,
        e.id)
        AND (l.state <> 'linked' OR (e.start_at, e.end_at, e.time_zone) IS DISTINCT
        FROM (a.start_at, a.end_at, a.time_zone))))
$$;

CREATE FUNCTION travel_planner.trip_reschedule_preview(
    h TEXT,
    p_trip UUID,
    p_new_start DATE,
    p_new_end DATE
)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT travel_planner.trip_reschedule_preview_0341(h, p_trip, p_new_start, p_new_end)
    || jsonb_build_object('calendarLinksCount', (
        SELECT count(*) FROM couple_calendar.event_source_links l
        JOIN travel_planner.activities a ON a.id = l.source_resource_id
        WHERE a.trip_id = p_trip AND l.purpose = 'calendar' AND l.scope = 'event'
        AND l.state IN ('linked', 'pending_sync', 'conflict')
        AND app_internal.can_read_resource(h, a.id) AND app_internal.can_read_resource(h, l.event_id)))
$$;
