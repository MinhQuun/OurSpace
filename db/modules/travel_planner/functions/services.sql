-- Travel Planner / Services

CREATE FUNCTION app_internal.trip_document(h TEXT, cmd UUID, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    d travel_planner.documents%ROWTYPE;
    trip UUID := (q->>'tripId')::UUID;
    service UUID := (q->>'serviceId')::UUID;
    op TEXT := q->>'op';
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF op IN ('preview', 'download') THEN
        SELECT * INTO d FROM travel_planner.documents x
        WHERE x.id = (q->>'id')::UUID AND travel_planner.document_visible(h, x, op = 'download');
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    ELSIF op IN ('reserve', 'finish') AND cmd IS NOT NULL THEN
        PERFORM travel_planner.require_trip_access(h, trip, 'edit');
        IF EXISTS (SELECT FROM travel_planner.trips WHERE id = trip
            AND (status = 'cancelled' OR is_archived))
            OR (service IS NOT NULL AND NOT EXISTS (
            SELECT FROM travel_planner.services WHERE trip_id = trip
            AND id = service
        )) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF op = 'reserve' THEN
            INSERT INTO travel_planner.documents(trip_id, service_id, owner_id, command_id,
                file_name, mime, byte_size, sha256)
            VALUES (trip, service, actor, cmd, q->>'name', q->>'mime', (q->>'size')::INT, q->>
                'sha256')
            ON CONFLICT(owner_id, command_id) DO NOTHING;
        END IF;
        SELECT * INTO d FROM travel_planner.documents WHERE owner_id = actor
            AND command_id = cmd FOR UPDATE;
        IF NOT FOUND OR (d.trip_id, d.service_id, d.file_name, d.mime, d.byte_size, d.sha256) IS
            DISTINCT FROM
        (trip, service, q->>'name', q->>'mime', (q->>'size')::INT, q->>'sha256') THEN
            RAISE EXCEPTION 'upload conflict' USING ERRCODE = '40001';
        END IF;
        IF op = 'finish' AND NOT d.is_ready THEN
            INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action,
                request_hash, result_ref)
            VALUES (actor, cmd, 'M04', 'document.upload', encode(sha256(convert_to(q::TEXT, 'UTF8')),
                'hex'), d.id)
            ON CONFLICT(actor_id, command_id) DO NOTHING;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
            END IF;
            UPDATE travel_planner.documents SET is_ready = TRUE WHERE id = d.id
                RETURNING * INTO d;
            INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
                resource_id)
            VALUES (gen_random_uuid(), actor, cmd, 'M04', 'document.upload', trip);
        END IF;
    ELSE
        RAISE EXCEPTION 'invalid action' USING ERRCODE = '22023';
    END IF;
    RETURN jsonb_build_object('id', d.id, 'mime', d.mime, 'bucket', 'trip-documents', 'object_key',
        d.object_key,
        'sha256', d.sha256, 'byte_size', d.byte_size, 'ready', d.is_ready);
END
$$;

CREATE FUNCTION travel_planner.change_service(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    trip UUID := (q->>'tripId')::UUID;
    target UUID := (q->>'id')::UUID;
    parent account_platform.resources%ROWTYPE;
    old_service travel_planner.services%ROWTYPE;
    item travel_planner.services%ROWTYPE;
    activity UUID;
    grant_id UUID;
    mode TEXT := q->>'access';
BEGIN
    IF q->>'op' = 'document.access' THEN
        PERFORM travel_planner.require_trip_access(h, trip, 'read');
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB OR mode IS NULL
            OR mode NOT IN ('private', 'preview', 'download') THEN
            RAISE EXCEPTION 'invalid access' USING ERRCODE = '22023';
        END IF;
        IF mode <> 'private' THEN
            PERFORM travel_planner.require_trip_access(h, trip, 'edit');
            SELECT g.id INTO grant_id FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
                AND s.state = 'active'
            WHERE g.resource_id = trip AND g.revoked_at IS NULL FOR SHARE OF g, s;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        END IF;
        PERFORM FROM travel_planner.documents WHERE id = target AND owner_id = actor
            AND trip_id = trip AND is_ready FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE travel_planner.documents SET shared_grant_id = grant_id, can_download = (mode =
            'download'), version = version+1
        WHERE id = target AND version = (q->>'version')::BIGINT;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'access conflict' USING ERRCODE = '40001';
        END IF;
        RETURN target;
    END IF;
    parent := travel_planner.require_trip_access(h, trip, 'edit');
    IF EXISTS (SELECT FROM travel_planner.trips WHERE id = trip AND (status = 'cancelled'
        OR is_archived)) THEN
        RAISE EXCEPTION 'trip conflict' USING ERRCODE = '40001';
    END IF;
    IF target IS NOT NULL THEN
        SELECT * INTO old_service FROM travel_planner.services WHERE id = target
            AND trip_id = trip FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE account_platform.resources SET version = version+1
        WHERE id = target AND version = (q->>'version')::BIGINT AND deleted_at IS NULL;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'service conflict' USING ERRCODE = '40001';
        END IF;
        IF old_service.kind IS DISTINCT FROM q->>'kind' THEN
            RAISE EXCEPTION 'invalid kind' USING ERRCODE = '22023';
        END IF;
    ELSE
        target := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (target, 'M04', q->>'kind', parent.owner_id);
    END IF;
    item.id := target;
    item.trip_id := trip;
    item.kind := q->>'kind';
    item.title := btrim(q->>'title');
    item.service_type := btrim(q->>'service_type');
    item.provider := COALESCE(q->>'provider', '');
    item.status := COALESCE(q->>'status', 'planned');
    item.booking_id := NULLIF(q->>'booking_id', '')::UUID;
    item.departure := COALESCE(q->>'departure', '');
    item.arrival := COALESCE(q->>'arrival', '');
    item.starts_local := COALESCE(q->>'starts_local', '');
    item.ends_local := COALESCE(q->>'ends_local', '');
    item.start_zone := COALESCE(q->>'start_zone', '');
    item.end_zone := COALESCE(q->>'end_zone', '');
    item.start_offset := (q->>'start_offset')::INT;
    item.end_offset := (q->>'end_offset')::INT;
    item.start_at := travel_planner.service_time(item.starts_local, item.start_zone, item.start_offset);
    item.end_at := travel_planner.service_time(item.ends_local, item.end_zone, item.end_offset);
    item.participants := COALESCE(q->>'participants', 'unknown');
    item.estimate := NULLIF(q->>'estimate', '')::NUMERIC;
    item.currency := NULLIF(upper(q->>'currency'), '');
    item.notes := COALESCE(q->>'notes', '');
    item.created_by := COALESCE(old_service.created_by, actor);
    item.private_reference := CASE WHEN item.created_by = actor THEN COALESCE(q->>
        'private_reference', '')
    ELSE old_service.private_reference END;
    item.needs_provider_recheck := COALESCE(old_service.needs_provider_recheck, FALSE)
        AND q->'checkedProvider' IS DISTINCT FROM 'true'::JSONB;
    item.updated_at := clock_timestamp();
    IF item.booking_id IS NOT NULL AND NOT EXISTS (
        SELECT FROM travel_planner.bookings b WHERE b.id = item.booking_id
        AND b.trip_id = trip
    ) THEN
        RAISE EXCEPTION 'invalid booking' USING ERRCODE = '22023';
    END IF;
    IF item.kind = 'transport' AND (btrim(item.departure) = '' OR btrim(item.arrival) = '') THEN
        RAISE EXCEPTION 'invalid route' USING ERRCODE = '22023';
    END IF;
    IF item.starts_local <> '' AND item.ends_local <> '' AND (
        ((item.start_at IS NULL OR item.end_at IS NULL) AND LEFT(item.ends_local, 10) < LEFT(item.starts_local,
        10))
        OR (item.kind = 'stay' AND LEFT(item.ends_local, 10) = LEFT(item.starts_local, 10)
        AND q->'sameDay' IS DISTINCT FROM 'true'::JSONB)
    ) THEN
        RAISE EXCEPTION 'invalid range' USING ERRCODE = '22023';
    END IF;
    IF item.status = 'cancelled' AND q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    INSERT INTO travel_planner.services SELECT item.*
    ON CONFLICT(id) DO UPDATE SET
    title = item.title, service_type = item.service_type, provider = item.provider, status = item.status,
        booking_id = item.booking_id, departure = item.departure, arrival = item.arrival,
        starts_local = item.starts_local,
        ends_local = item.ends_local, start_zone = item.start_zone, end_zone = item.end_zone,
        start_at = item.start_at,
        end_at = item.end_at, start_offset = item.start_offset, end_offset = item.end_offset,
        participants = item.participants,
        estimate = item.estimate, currency = item.currency, notes = item.notes, private_reference =
        item.private_reference,
        needs_provider_recheck = item.needs_provider_recheck, updated_at = item.updated_at;
    IF old_service.id IS NULL THEN
        PERFORM travel_planner.sync_child_grants_from_trip(trip, target);
    END IF;
    IF q ? 'activities' THEN
        DELETE FROM travel_planner.service_activities WHERE service_id = target;
        FOR activity IN SELECT value::UUID FROM jsonb_array_elements_text(q->'activities') LOOP
            IF NOT EXISTS (SELECT FROM travel_planner.activities WHERE id = activity
                AND trip_id = trip
                AND app_internal.can_read_resource(h, id)) THEN
                RAISE EXCEPTION 'invalid activity' USING ERRCODE = '22023';
            END IF;
            INSERT INTO travel_planner.service_activities VALUES (target, activity) ON CONFLICT DO
                NOTHING;
        END LOOP;
    END IF;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp()
        WHERE id = trip;
    UPDATE account_platform.resources SET version = version+1 WHERE id = trip;
    PERFORM travel_planner.log_history(trip, actor, 'service.save',
        item.title || ' · ' || COALESCE(old_service.status || ' → ', '') || item.status,
        jsonb_build_object('service', target, 'previousBooking', old_service.booking_id, 'booking',
        item.booking_id));
    RETURN target;
END
$$;

CREATE FUNCTION travel_planner.document_visible(
    h TEXT,
    d travel_planner.documents,
    download BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT d.is_ready AND app_internal.can_read_resource(h, d.trip_id)
        AND (d.owner_id = app_internal.session_actor(h) OR (
        (NOT download OR d.can_download) AND EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        JOIN account_platform.resources r ON r.id = g.resource_id AND r.deleted_at IS NULL
        WHERE g.resource_id = d.trip_id AND g.id = d.shared_grant_id
        AND g.revoked_at IS NULL
        AND (g.grantee_id = d.owner_id OR r.owner_id = d.owner_id)
        AND app_internal.session_actor(h) IN (g.grantee_id, r.owner_id)
    )
    ))
$$;

CREATE FUNCTION travel_planner.read_services(h TEXT, trip UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
BEGIN
    IF actor IS NULL OR NOT app_internal.can_read_resource(h, trip) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN jsonb_build_object(
        'services', COALESCE((
        SELECT jsonb_agg((to_jsonb(s)-'private_reference'-'created_by') || jsonb_build_object(
        'version', r.version, 'mine', s.created_by = actor,
        'private_reference', CASE WHEN s.created_by = actor THEN s.private_reference END,
        'activities', COALESCE((SELECT jsonb_agg(a.activity_id) FROM travel_planner.service_activities
        a
        WHERE a.service_id = s.id AND app_internal.can_read_resource(h, a.activity_id)), '[]'::JSONB)
    ) ORDER BY s.starts_local, s.id)
        FROM travel_planner.services s JOIN account_platform.resources r ON r.id = s.id
        WHERE s.trip_id = trip AND r.deleted_at IS NULL
    ), '[]'::JSONB),
        'documents', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('id', d.id, 'name', d.file_name, 'serviceId', d.service_id,
        'mine', d.owner_id = actor, 'version', d.version, 'download', d.can_download,
        'shared', EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.id = d.shared_grant_id AND g.revoked_at IS NULL)
    ) ORDER BY d.created_at) FROM travel_planner.documents d
        WHERE d.trip_id = trip AND travel_planner.document_visible(h, d, FALSE)
    ), '[]'::JSONB)
    );
END
$$;

CREATE FUNCTION travel_planner.service_time(local_value TEXT, ZONE TEXT, utc_offset INTEGER)
RETURNS TIMESTAMP WITH TIME ZONE
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    instant TIMESTAMPTZ;
BEGIN
    IF local_value = '' THEN
        RETURN NULL;
    END IF;
    IF local_value ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
        PERFORM local_value::DATE;
        RETURN NULL;
    END IF;
    IF local_value !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$'
        OR utc_offset IS NULL
        OR NOT travel_planner.validate_timezone(ZONE) THEN
        RAISE EXCEPTION 'invalid local time' USING ERRCODE = '22023';
    END IF;
    instant := (local_value::TIMESTAMP AT TIME ZONE 'UTC')-make_interval(mins => utc_offset);
    IF instant AT TIME ZONE ZONE IS DISTINCT FROM local_value::TIMESTAMP THEN
        RAISE EXCEPTION 'invalid offset' USING ERRCODE = '22023';
    END IF;
    RETURN instant;
END
$_$;
