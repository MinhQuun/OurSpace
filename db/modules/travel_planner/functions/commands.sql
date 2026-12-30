-- Travel Planner / Commands

CREATE FUNCTION app_internal.write_travel_planner(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    op TEXT := COALESCE(q->>'op', '');
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    prior app_internal.command_receipts%ROWTYPE;
    guard_trip UUID;
    result UUID;
BEGIN
    IF op IN ('trip.duplicate', 'destination.reorder') THEN
        IF actor IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF cmd IS NULL OR q IS NULL OR octet_length(q::TEXT) > 65536 THEN
            RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
        END IF;
        PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::TEXT || cmd::TEXT, 0));
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.sessions WHERE token_hash = h
            AND account_id = actor
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;

        SELECT * INTO prior FROM app_internal.command_receipts
        WHERE actor_id = actor AND command_id = cmd;
        IF FOUND THEN
            IF prior.module <> 'M04' OR prior.request_hash <> fingerprint THEN
                RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
            END IF;
            IF NOT app_internal.can_read_resource(h, prior.result_ref) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            RETURN prior.result_ref;
        END IF;

        IF op = 'trip.duplicate' THEN
            result := travel_planner.duplicate_trip(h, actor, q);
        ELSE
            result := travel_planner.reorder_destinations(h, actor, q);
        END IF;

        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (actor, cmd, 'M04', op, fingerprint, result);
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), actor, cmd, 'M04', op, result);
        RETURN result;
    END IF;

    IF op IN ('trip.save', 'trip.reschedule', 'destination.save', 'destination.delete', 'day.save',
        'trip.status') THEN
        guard_trip := NULLIF(q->>'id', '')::UUID;
        IF actor IS NOT NULL AND cmd IS NOT NULL AND guard_trip IS NOT NULL THEN
            PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::TEXT || cmd::TEXT, 0));
            IF NOT EXISTS (
                SELECT FROM app_internal.command_receipts
                WHERE actor_id = actor AND command_id = cmd
            ) THEN
                PERFORM travel_planner.require_trip_access(h, guard_trip, 'edit');
                IF EXISTS (
                    SELECT FROM travel_planner.trips
                    WHERE id = guard_trip
                    AND (is_archived OR (op <> 'trip.status' AND status = 'cancelled'))
                ) THEN
                    RAISE EXCEPTION 'trip conflict' USING ERRCODE = '40001';
                END IF;
            END IF;
        END IF;
    END IF;

    RETURN app_internal.write_travel_planner_0347(h, cmd, q);
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_travel_planner_0341(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR octet_length(q::TEXT) > 65536 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::TEXT || cmd::TEXT, 0));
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
        IF prior.module <> 'M04' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF NOT app_internal.can_read_resource(h, prior.result_ref) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;

    target := travel_planner.change_trip(h, actor, cmd, q);
    IF NOT EXISTS (
        SELECT FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = h
        AND expires_at > clock_timestamp() AND revoked_at IS NULL
    ) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M04', COALESCE(q->>'op', 'unknown'), fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M04', COALESCE(q->>'op', 'unknown'), target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_travel_planner_0342(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    op TEXT := COALESCE(q->>'op', '');
    result UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
BEGIN
    IF op IN ('activity.save', 'activity.move', 'activity.reorder', 'activity.duplicate',
        'activity.status', 'activity.delete') THEN
        IF cmd IS NULL OR octet_length(q::TEXT) > 65536 THEN
            RAISE EXCEPTION 'invalid command' USING ERRCODE = '22023';
        END IF;
        IF actor IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::TEXT || cmd::TEXT, 0));
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.sessions WHERE token_hash = h
            AND account_id = actor
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO prior FROM app_internal.command_receipts
        WHERE actor_id = actor AND command_id = cmd;
        IF FOUND THEN
            IF prior.module <> 'M04' OR prior.request_hash <> fingerprint THEN
                RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
            END IF;
            IF NOT app_internal.can_read_resource(h, (q->>'tripId')::UUID) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            RETURN prior.result_ref;
        END IF;
        result := travel_planner.change_itinerary(h, actor, cmd, q);
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (actor, cmd, 'M04', op, fingerprint, result);
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), actor, cmd, 'M04', op, result);
        RETURN result;
    END IF;

    result := app_internal.write_travel_planner_0341(h, cmd, q);
    IF op IN ('trip.grant', 'trip.revoke') THEN
        PERFORM travel_planner.sync_all_trip_children_grants(result);
    END IF;
    RETURN result;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_travel_planner_0343(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    prior app_internal.command_receipts%ROWTYPE;
    result UUID;
    child UUID;
BEGIN
    IF q->>'op' NOT IN ('service.save', 'document.access') THEN
        result := app_internal.write_travel_planner_0342(h, cmd, q);
        IF q->>'op' IN ('trip.grant', 'trip.revoke') THEN
            FOR child IN SELECT id FROM travel_planner.services WHERE trip_id = result
                AND kind <> 'booking' LOOP
                PERFORM travel_planner.sync_child_grants_from_trip(result, child);
            END LOOP;
        END IF;
        RETURN result;
    END IF;
    IF actor IS NULL OR cmd IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM travel_planner.require_trip_access(h, (q->>'tripId')::UUID, 'read');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M04' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    result := travel_planner.change_service(h, actor, q);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M04', q->>'op', fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M04', q->>'op', (q->>'tripId')::UUID);
    RETURN result;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_travel_planner_0344(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    prior app_internal.command_receipts%ROWTYPE;
    trip UUID := (q->>'tripId')::UUID;
    result UUID;
BEGIN
    IF COALESCE(q->>'op', '') NOT IN ('list.create', 'list.copy', 'item.save', 'item.tick',
        'item.remove', 'item.restore',
        'budget.save', 'expense.link', 'expense.create', 'expense.unlink') THEN
        RETURN app_internal.write_travel_planner_0343(h, cmd, q);
    END IF;
    IF actor IS NULL OR cmd IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM travel_planner.require_trip_access(h, trip, 'edit');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M04' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF q->>'op' LIKE 'expense.%' AND NOT app_internal.can_read_resource(h, prior.result_ref)
            THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;
    result := travel_planner.change_preparation(h, actor, q);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M04', q->>'op', fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M04', q->>'op', trip);
    IF q->>'op' LIKE 'expense.%' THEN
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), actor, cmd, 'M07', q->>'op', result);
    END IF;
    RETURN result;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_travel_planner_0345(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    prior app_internal.command_receipts%ROWTYPE;
    trip UUID := (q->>'tripId')::UUID;
    result UUID;
    op TEXT := q->>'op';
    previous JSONB;
    d INTEGER;
BEGIN
    IF actor IS NULL OR cmd IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::TEXT || cmd::TEXT, 0));
    IF op = 'trip.reschedule' OR (op = 'activity.save' AND q->>'id' IS NOT NULL) THEN
        IF op = 'trip.reschedule' THEN
            trip := (q->>'id')::UUID;
        END IF;
        PERFORM travel_planner.require_trip_access(h, trip, 'edit');
        IF EXISTS (SELECT FROM app_internal.command_receipts WHERE actor_id = actor
            AND command_id = cmd) THEN
            RETURN app_internal.write_travel_planner_0344(h, cmd, q);
        END IF;
        SELECT jsonb_object_agg(a.id, travel_planner.event_schedule(a)) INTO previous
        FROM travel_planner.activities a WHERE a.trip_id = trip AND app_internal.can_read_resource(h,
            a.id);
        result := app_internal.write_travel_planner_0344(h, cmd, q);
        IF op = 'trip.reschedule' AND q->>'mode' = 'shift_by_offset' THEN
            SELECT LEAST(60, end_date-start_date+1) INTO d FROM travel_planner.trips
                WHERE id = trip;
            UPDATE account_platform.resources SET version = version+1
                WHERE id IN (
                SELECT a.id FROM travel_planner.activities a WHERE a.trip_id = trip
                AND a.day_id IS NULL
                AND previous->a.id::TEXT IS DISTINCT FROM 'null'::JSONB
                AND a.start_at IS NULL);
            UPDATE account_platform.resources SET version = version+1
                WHERE id IN (
                SELECT a.id FROM travel_planner.activities a JOIN travel_planner.trip_days td ON td.id
                = a.day_id
                WHERE a.trip_id = trip AND td.day_index > d);
            UPDATE travel_planner.activities SET day_id = NULL, updated_at = clock_timestamp()
            WHERE trip_id = trip AND day_id IN (SELECT id FROM travel_planner.trip_days
                WHERE trip_id = trip AND day_index > d);
            UPDATE travel_planner.trip_days SET calendar_date = NULL
                WHERE trip_id = trip AND day_index > d;
            INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, time_zone)
            SELECT trip, i, t.start_date+i-1, t.time_zone FROM travel_planner.trips t CROSS
                JOIN generate_series(1, d) i
            WHERE t.id = trip ON CONFLICT(trip_id, day_index) DO UPDATE
                SET calendar_date = excluded.calendar_date
            WHERE travel_planner.trip_days.calendar_date IS NULL;
        END IF;
        IF op = 'activity.save' OR q->'syncCalendar' = 'true'::JSONB THEN
            PERFORM travel_planner.sync_changes(h, actor, trip, previous);
        END IF;
        RETURN result;
    ELSIF op NOT LIKE 'source.%' THEN
        IF op = 'item.save' AND NULLIF(q->>'related', '') IS NOT NULL
            AND NOT EXISTS (
            SELECT FROM travel_planner.expense_targets_0344(h, trip) t
            WHERE t = NULLIF(q->>'related', '')::UUID
        ) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF op = 'activity.status' AND q->>'status' = 'cancelled' AND EXISTS (
            SELECT FROM couple_calendar.event_source_links WHERE source_resource_id = (q->>'id')::UUID
            AND state IN ('linked', 'pending_sync', 'conflict') AND app_internal.can_read_resource(h,
            event_id)
        ) THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        RETURN app_internal.write_travel_planner_0344(h, cmd, q);
    END IF;
    PERFORM travel_planner.require_trip_access(h, trip, 'edit');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M04' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF NOT app_internal.can_read_resource(h, prior.result_ref) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;
    result := travel_planner.change_source(h, actor, q);
    IF op NOT IN ('source.visit', 'source.unvisit') THEN
        UPDATE account_platform.resources SET version = version+1 WHERE id = trip;
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = trip;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M04', q->>'op', fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M04', q->>'op', trip);
    RETURN result;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_travel_planner_0346(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    prior app_internal.command_receipts%ROWTYPE;
    trip UUID := (q->>'tripId')::UUID;
    result UUID;
    op TEXT := COALESCE(q->>'op', '');
BEGIN
    IF op NOT LIKE 'memory.%' THEN
        RETURN app_internal.write_travel_planner_0345(h, cmd, q);
    END IF;
    IF actor IS NULL OR cmd IS NULL OR trip IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM travel_planner.require_trip_access(h, trip, 'edit');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M04' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF prior.result_ref <> trip AND NOT app_internal.can_read_resource(h, prior.result_ref) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;
    result := travel_planner.change_memory(h, actor, trip, q);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M04', op, fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M04', op, trip);
    RETURN result;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_travel_planner_0347(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    prior app_internal.command_receipts%ROWTYPE;
    trip UUID := (q->>'tripId')::UUID;
    result UUID;
    op TEXT := COALESCE(q->>'op', '');
BEGIN
    IF op NOT IN ('trip.trash', 'trip.export') THEN
        RETURN app_internal.write_travel_planner_0346(h, cmd, q);
    END IF;
    IF actor IS NULL OR cmd IS NULL OR trip IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::TEXT || cmd::TEXT, 0));
    IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    IF op = 'trip.export' THEN
        PERFORM travel_planner.require_trip_access(h, trip, 'read');
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M04' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF op = 'trip.trash' AND NOT EXISTS (SELECT FROM account_platform.trashed_items
            WHERE id = prior.result_ref AND owner_id = actor AND state = 'trashed') THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF op = 'trip.trash' THEN
        result := travel_planner.trash_trip(h, actor, trip, q);
    ELSE
        result := gen_random_uuid();
        INSERT INTO account_platform.export_jobs(id, account_id, scope, status, result_ref,
            completed_at)
        VALUES (result, actor, CASE WHEN (travel_planner.trip_access_info(h, trip)->>'isShared')::BOOLEAN
            THEN 'shared' ELSE 'personal' END, 'completed', 'm04.trip:' || result, clock_timestamp());
        INSERT INTO travel_planner.export_requests VALUES (result, trip);
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M04', op, fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M04', op, trip);
    RETURN result;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;
