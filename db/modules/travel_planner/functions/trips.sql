-- Travel Planner / Trips

CREATE FUNCTION app_internal.apply_trip_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    ids UUID[];
    command UUID := gen_random_uuid();
BEGIN
    IF OLD.state = NEW.state THEN
        RETURN NEW;
    END IF;
    SELECT active_ids INTO ids FROM travel_planner.trash_contents WHERE item_id = OLD.id;
    IF NOT FOUND THEN
        RETURN NEW;
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = OLD.source_id
        AND module = 'M04'
        AND kind = 'trip' AND owner_id = OLD.owner_id AND deleted_at IS NOT NULL FOR UPDATE;
    IF NOT FOUND OR OLD.state <> 'trashed' THEN
        RAISE EXCEPTION 'trip recovery unavailable' USING ERRCODE = '23505';
    END IF;
    IF NEW.state = 'restored' THEN
        IF OLD.expires_at <= clock_timestamp() THEN
            RAISE EXCEPTION 'restore expired' USING ERRCODE = '23505';
        END IF;
        UPDATE account_platform.resources SET deleted_at = NULL, version = version+1
        WHERE id = ANY(ids) AND module = 'M04' AND deleted_at IS NOT NULL;
        PERFORM travel_planner.log_history(OLD.source_id, OLD.owner_id, 'trip.restore',
            'Đã khôi phục riêng tư. Các liên kết được kiểm tra theo quyền hiện tại.');
    ELSIF NEW.state = 'purged' THEN
        PERFORM travel_planner.purge_trip(OLD.source_id, OLD.owner_id);
        DELETE FROM travel_planner.trash_contents WHERE item_id = OLD.id;
        UPDATE account_platform.trashed_items SET title_key = 'Đã xóa'
            WHERE source_id = OLD.source_id AND source_module = 'M04';
    ELSE
        RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (OLD.owner_id, command, 'M04', 'trash.' || NEW.state,
        encode(sha256(convert_to(jsonb_build_array(OLD.id, NEW.state)::TEXT, 'UTF8')), 'hex'), OLD.source_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), OLD.owner_id, command, 'M04', 'trash.' || NEW.state, OLD.source_id);
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.trip_trash_manifest_valid(p_item_id UUID, p_trip_id UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM travel_planner.trash_contents c
        WHERE c.item_id = p_item_id AND p_trip_id = ANY(c.active_ids)
        AND EXISTS (SELECT 1 FROM travel_planner.trips t WHERE t.id = p_trip_id)
        AND NOT EXISTS (
        SELECT 1 FROM unnest(c.active_ids) AS child(id)
        WHERE child.id IS NULL OR (child.id <> p_trip_id
        AND NOT EXISTS (SELECT 1 FROM travel_planner.activities a WHERE a.id = child.id
        AND a.trip_id = p_trip_id)
        AND NOT EXISTS (SELECT 1 FROM travel_planner.services s WHERE s.id = child.id
        AND s.trip_id = p_trip_id))
    )
    );
$$;

CREATE FUNCTION travel_planner.change_preparation(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    trip UUID := (q->>'tripId')::UUID;
    op TEXT := q->>'op';
    list_id UUID := (q->>'listId')::UUID;
    target UUID := (q->>'id')::UUID;
    assigned UUID := NULLIF(q->>'assignee', '')::UUID;
    related UUID := NULLIF(q->>'related', '')::UUID;
    label TEXT := btrim(q->>'title');
    template travel_planner.checklists%ROWTYPE;
    parent account_platform.resources%ROWTYPE;
BEGIN
    parent := travel_planner.require_trip_access(h, trip, 'edit');
    IF EXISTS (SELECT FROM travel_planner.trips WHERE id = trip AND (status = 'cancelled'
        OR is_archived)) THEN
        RAISE EXCEPTION 'trip conflict' USING ERRCODE = '40001';
    END IF;
    IF op IN ('expense.link', 'expense.create', 'expense.unlink') THEN
        RETURN budget_savings.trip_expense(h, trip, q);
    ELSIF op = 'budget.save' THEN
        IF (q->>'amount')::NUMERIC <> round((q->>'amount')::NUMERIC, 2) THEN
            RAISE EXCEPTION 'invalid amount' USING ERRCODE = '22023';
        END IF;
        IF target IS NULL THEN
            INSERT INTO travel_planner.budget_lines(trip_id, category, amount, currency)
            VALUES (trip, label, (q->>'amount')::NUMERIC, q->>'currency')
                RETURNING id INTO target;
        ELSE
            UPDATE travel_planner.budget_lines SET amount = (q->>'amount')::NUMERIC, version =
                version+1
            WHERE id = target AND trip_id = trip AND version = (q->>'version')::BIGINT;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'budget conflict' USING ERRCODE = '40001';
            END IF;
        END IF;
    ELSIF op = 'list.create' THEN
        INSERT INTO travel_planner.checklists(trip_id, kind, title)
            VALUES (trip, q->>'kind', label) RETURNING id INTO target;
    ELSIF op = 'list.copy' THEN
        SELECT * INTO template FROM travel_planner.checklists WHERE id = list_id
            AND app_internal.can_read_resource(h, trip_id);
        IF NOT FOUND OR q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        INSERT INTO travel_planner.checklists(trip_id, kind, title)
            VALUES (trip, template.kind, label) RETURNING id INTO target;
        INSERT INTO travel_planner.checklist_items(checklist_id, title, category, quantity)
        SELECT target, i.title, i.category, i.quantity FROM travel_planner.checklist_items i
        WHERE i.checklist_id = list_id AND NOT i.is_deleted AND q->'items' ? i.id::TEXT
            ORDER BY i.created_at;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'invalid items' USING ERRCODE = '22023';
        END IF;
    ELSE
        IF NOT EXISTS (SELECT FROM travel_planner.checklists WHERE id = list_id
            AND trip_id = trip)
            OR (related IS NOT NULL AND (related = trip OR related NOT IN (SELECT travel_planner.expense_targets
            (h, trip))))
            OR (assigned IS NOT NULL AND assigned <> parent.owner_id
            AND NOT EXISTS (
            SELECT FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON
            s.id = g.space_id
            WHERE g.resource_id = trip AND g.grantee_id = assigned
            AND g.revoked_at IS NULL AND s.state = 'active'
        )) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF op = 'item.save' AND target IS NULL THEN
            INSERT INTO travel_planner.checklist_items(checklist_id, title, category, quantity,
                assignee_id, due_date, notes, related_id)
            VALUES (list_id, label, COALESCE(q->>'category', ''), COALESCE((q->>'quantity')::INT, 1),
                assigned,
                NULLIF(q->>'due', '')::DATE, COALESCE(q->>'notes', ''), related)
                RETURNING id INTO target;
        ELSIF op = 'item.save' THEN
            UPDATE travel_planner.checklist_items SET title = label, category = COALESCE(q->>
                'category', ''),
                quantity = COALESCE((q->>'quantity')::INT, 1), assignee_id = assigned, due_date =
                NULLIF(q->>'due', '')::DATE,
                notes = COALESCE(q->>'notes', ''), related_id = related, version = version+1
            WHERE id = target AND checklist_id = list_id AND NOT is_deleted
                AND version = (q->>'version')::BIGINT;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'item conflict' USING ERRCODE = '40001';
            END IF;
        ELSIF op IN ('item.tick', 'item.remove', 'item.restore') THEN
            UPDATE travel_planner.checklist_items SET version = version+1, is_deleted = (op =
                'item.remove'),
                is_done = CASE WHEN op = 'item.tick' THEN (q->>'done')::BOOLEAN
                ELSE is_done END
            WHERE id = target AND checklist_id = list_id AND is_deleted = (op = 'item.restore')
                AND version = (q->>'version')::BIGINT
            RETURNING title INTO label;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'item conflict' USING ERRCODE = '40001';
            END IF;
        ELSE
            RAISE EXCEPTION 'invalid preparation' USING ERRCODE = '22023';
        END IF;
    END IF;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp()
        WHERE id = trip;
    UPDATE account_platform.resources SET version = version+1 WHERE id = trip;
    PERFORM travel_planner.log_history(trip, actor, op, op || ' · ' || label, jsonb_build_object(
        'id', target, 'done', q->'done'));
    RETURN target;
END
$$;

CREATE FUNCTION travel_planner.change_trip(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    op TEXT := q->>'op';
    target UUID := NULLIF(q->>'id', '')::UUID;
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    t travel_planner.trips%ROWTYPE;
    new_status TEXT;
    new_start DATE;
    new_end DATE;
    mode TEXT;
    day_offset INTEGER := 0;
    opt record;
    new_trip UUID;
    copy_dest BOOLEAN;
    copy_days BOOLEAN;
    copy_notes BOOLEAN;
    dest_id UUID;
    day_id UUID;
    next_pos INTEGER;
    ids JSONB;
    elem TEXT;
    d_idx INTEGER := 0;
    preview JSONB;
    total_days INTEGER;
    old_day record;
BEGIN
    IF op = 'trip.create' OR op = 'trip.save' THEN
        RETURN travel_planner.save_trip(h, actor, q);
    END IF;

    IF op = 'trip.status' THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        new_status := q->>'status';
        IF new_status NOT IN ('dreaming', 'planning', 'ready', 'in_progress', 'completed',
            'cancelled') THEN
            RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
        END IF;
        PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
        SELECT * INTO t FROM travel_planner.trips WHERE id = target FOR UPDATE;
        UPDATE travel_planner.trips
        SET status = new_status,
            status_changed_at = clock_timestamp(),
            updated_at = clock_timestamp()
        WHERE id = target;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = target;
        PERFORM travel_planner.log_history(target, actor, 'trip.status',
            'Chuyển trạng thái: ' || t.status || ' → ' || new_status,
            jsonb_build_object('from', t.status, 'to', new_status));
        RETURN target;
    END IF;

    IF op IN ('trip.archive', 'trip.unarchive') THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        PERFORM travel_planner.require_trip_access(h, target, 'owner', rev);
        UPDATE travel_planner.trips
        SET is_archived = (op = 'trip.archive'), updated_at = clock_timestamp()
        WHERE id = target;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = target;
        PERFORM travel_planner.log_history(target, actor, op,
            CASE WHEN op = 'trip.archive' THEN 'Lưu trữ chuyến đi'
            ELSE 'Bỏ lưu trữ chuyến đi' END);
        RETURN target;
    END IF;

    IF op = 'trip.duplicate' THEN
        PERFORM travel_planner.require_trip_access(h, target, 'read');
        SELECT * INTO t FROM travel_planner.trips WHERE id = target;
        copy_dest := COALESCE((q->>'copyDestinations')::BOOLEAN, TRUE);
        copy_days := COALESCE((q->>'copyDays')::BOOLEAN, TRUE);
        copy_notes := COALESCE((q->>'copyNotes')::BOOLEAN, TRUE);
        new_trip := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
        VALUES (new_trip, 'M04', 'trip', actor);
        -- Duplicate always starts Private, status=planning, never copies actual expenses/visits/bookings/docs/M05 events
        INSERT INTO travel_planner.trips(
            id, title, description, trip_kind, status, date_certainty,
            tentative_period, start_date, end_date, time_zone, main_currency
        ) VALUES (
            new_trip,
            LEFT(COALESCE(NULLIF(btrim(COALESCE(q->>'title', '')), ''), t.title || ' (Bản sao)'),
            200),
            CASE WHEN copy_notes THEN t.description ELSE '' END,
            t.trip_kind,
            'planning',
            'unknown',
            '',
            NULL,
            NULL,
            t.time_zone,
            t.main_currency
        );
        IF copy_dest THEN
            INSERT INTO travel_planner.trip_destinations(trip_id, name, country, region, notes,
                place_id, position)
            SELECT new_trip, d.name, d.country, d.region,
                CASE WHEN copy_notes THEN d.notes ELSE '' END,
                CASE WHEN d.place_id IS NOT NULL AND app_internal.can_read_resource(h, d.place_id)
                THEN d.place_id END,
                d.position
            FROM travel_planner.trip_destinations d WHERE d.trip_id = target
            ORDER BY d.position, d.id;
        END IF;
        IF copy_days THEN
            INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, title, notes,
                time_zone)
            SELECT new_trip, d.day_index, NULL, d.title,
                CASE WHEN copy_notes THEN d.notes ELSE '' END,
                d.time_zone
            FROM travel_planner.trip_days d WHERE d.trip_id = target
            ORDER BY d.day_index;
        END IF;
        PERFORM travel_planner.log_history(new_trip, actor, 'trip.duplicate',
            'Nhân bản từ chuyến đi trước (không sao chép chi phí/booking/tài liệu riêng)',
            jsonb_build_object('sourceTripId', target));
        RETURN new_trip;
    END IF;

    IF op = 'trip.reschedule' THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        mode := COALESCE(q->>'mode', '');
        IF mode NOT IN ('shift_by_offset', 'keep_existing') THEN
            RAISE EXCEPTION 'invalid reschedule mode' USING ERRCODE = '22023';
        END IF;
        new_start := NULLIF(q->>'startDate', '')::DATE;
        new_end := NULLIF(q->>'endDate', '')::DATE;
        IF new_start IS NULL OR new_end IS NULL OR new_end < new_start THEN
            RAISE EXCEPTION 'invalid date range' USING ERRCODE = '22023';
        END IF;
        PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
        SELECT * INTO t FROM travel_planner.trips WHERE id = target FOR UPDATE;
        preview := travel_planner.trip_reschedule_preview(h, target, new_start, new_end);
        IF t.start_date IS NOT NULL THEN
            day_offset := (new_start - t.start_date);
        END IF;
        IF mode = 'shift_by_offset' AND day_offset <> 0 THEN
            FOR old_day IN
            SELECT * FROM travel_planner.trip_days WHERE trip_id = target
                AND calendar_date IS NOT NULL
            ORDER BY day_index
            LOOP
                IF (old_day.calendar_date + day_offset) < new_start
                    OR (old_day.calendar_date + day_offset) > new_end THEN
                    -- Keep activities by moving them to Unscheduled rather than deleting
                    IF to_regclass('travel_planner.activities') IS NOT NULL THEN
                        EXECUTE
                            $u$
              UPDATE travel_planner.activities
              SET day_id = NULL, start_local = NULL, start_at = NULL, start_offset_minutes = NULL,
                  end_local = NULL, end_at = NULL, end_offset_minutes = NULL, updated_at = clock_timestamp()
              WHERE trip_id = $1 AND day_id = $2
            $u$
                            USING target, old_day.id;
                    END IF;
                    UPDATE travel_planner.trip_days SET calendar_date = NULL, updated_at =
                        clock_timestamp() WHERE id = old_day.id;
                ELSE
                    UPDATE travel_planner.trip_days
                    SET calendar_date = old_day.calendar_date + day_offset, updated_at =
                        clock_timestamp()
                    WHERE id = old_day.id;
                END IF;
            END LOOP;
            -- Flag confirmed bookings for manual provider recheck (D08)
            IF to_regclass('travel_planner.bookings') IS NOT NULL THEN
                EXECUTE
                    $b$
          UPDATE travel_planner.bookings
          SET needs_provider_recheck = true, updated_at = clock_timestamp()
          WHERE trip_id = $1 AND status IN ('booked','confirmed')
        $b$
                    USING target;
            END IF;
        ELSE
            IF to_regclass('travel_planner.bookings') IS NOT NULL THEN
                EXECUTE
                    $b$
          UPDATE travel_planner.bookings
          SET needs_provider_recheck = true, updated_at = clock_timestamp()
          WHERE trip_id = $1 AND status IN ('booked','confirmed')
        $b$
                    USING target;
            END IF;
        END IF;
        -- Ensure logical days cover new range when no days existed
        IF (SELECT count(*) FROM travel_planner.trip_days WHERE trip_id = target) = 0 THEN
            total_days := LEAST(60, (new_end - new_start) + 1);
            FOR d_idx IN 1..total_days LOOP
                INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, time_zone)
                VALUES (target, d_idx, new_start + (d_idx - 1), t.time_zone);
            END LOOP;
        END IF;
        UPDATE travel_planner.trips
        SET start_date = new_start,
            end_date = new_end,
            date_certainty = 'confirmed',
            tentative_period = '',
            updated_at = clock_timestamp()
        WHERE id = target;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = target;
        PERFORM travel_planner.log_history(target, actor, 'trip.reschedule',
            'Dời ngày chuyến đi sang ' || new_start::TEXT || ' → ' || new_end::TEXT || ' (' || mode
            || ')',
            preview || jsonb_build_object('mode', mode));
        RETURN target;
    END IF;

    IF op IN ('trip.grant', 'trip.revoke') THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        PERFORM travel_planner.require_trip_access(
            h, target, CASE WHEN op = 'trip.grant' THEN 'owner' ELSE 'revoke' END, rev
        );
        IF op = 'trip.grant' THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
            WHERE role = q->>'role'
                AND space_id = (q->>'space')::UUID
                AND recipient_id = (q->>'recipient')::UUID;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.issue_resource_grant(
                h, gen_random_uuid(), target, opt.space_id, opt.recipient_id, opt.role, rev, TRUE
            );
            PERFORM travel_planner.log_history(target, actor, 'trip.grant',
                'Chia sẻ chuyến đi với vai trò ' || opt.role,
                jsonb_build_object('role', opt.role));
        ELSE
            PERFORM app_internal.revoke_resource_grant(
                h, gen_random_uuid(), target, (q->>'grant')::UUID, rev, TRUE
            );
            PERFORM travel_planner.log_history(target, actor, 'trip.revoke',
                'Thu hồi quyền truy cập chuyến đi');
        END IF;
        RETURN target;
    END IF;

    IF op = 'destination.save' THEN
        PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
        dest_id := NULLIF(q->>'destinationId', '')::UUID;
        IF length(btrim(COALESCE(q->>'name', ''))) = 0 OR length(btrim(q->>'name')) > 160 THEN
            RAISE EXCEPTION 'invalid destination' USING ERRCODE = '22023';
        END IF;
        IF dest_id IS NULL THEN
            SELECT COALESCE(max(position), 0) + 1 INTO next_pos
            FROM travel_planner.trip_destinations WHERE trip_id = target;
            INSERT INTO travel_planner.trip_destinations(trip_id, name, country, region, notes,
                position)
            VALUES (target, btrim(q->>'name'), COALESCE(q->>'country', ''), COALESCE(q->>'region',
                ''),
                COALESCE(q->>'notes', ''), next_pos);
        ELSE
            UPDATE travel_planner.trip_destinations
            SET name = btrim(q->>'name'),
                country = COALESCE(q->>'country', ''),
                region = COALESCE(q->>'region', ''),
                notes = COALESCE(q->>'notes', '')
            WHERE id = dest_id AND trip_id = target;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        END IF;
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = target;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = target;
        PERFORM travel_planner.log_history(target, actor, 'destination.save',
            'Cập nhật điểm đến: ' || btrim(q->>'name'));
        RETURN target;
    END IF;

    IF op = 'destination.delete' THEN
        PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
        DELETE FROM travel_planner.trip_destinations
        WHERE id = (q->>'destinationId')::UUID AND trip_id = target;
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = target;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = target;
        PERFORM travel_planner.log_history(target, actor, 'destination.delete',
            'Gỡ điểm đến khỏi chuyến đi (giữ nguyên lịch trình)');
        RETURN target;
    END IF;

    IF op = 'destination.reorder' THEN
        PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
        ids := q->'ids';
        IF jsonb_typeof(ids) <> 'array' THEN
            RAISE EXCEPTION 'invalid ids' USING ERRCODE = '22023';
        END IF;
        FOR elem IN SELECT jsonb_array_elements_text(ids) LOOP
            d_idx := d_idx + 1;
            UPDATE travel_planner.trip_destinations SET position = d_idx
            WHERE id = elem::UUID AND trip_id = target;
        END LOOP;
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = target;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = target;
        RETURN target;
    END IF;

    IF op = 'day.save' THEN
        PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
        day_id := NULLIF(q->>'dayId', '')::UUID;
        IF day_id IS NULL THEN
            SELECT COALESCE(max(day_index), 0) + 1 INTO next_pos
            FROM travel_planner.trip_days WHERE trip_id = target;
            INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, title, notes,
                time_zone)
            VALUES (target, next_pos, NULLIF(q->>'calendarDate', '')::DATE,
                COALESCE(q->>'title', ''), COALESCE(q->>'notes', ''),
                NULLIF(q->>'timeZone', ''));
        ELSE
            UPDATE travel_planner.trip_days
            SET calendar_date = NULLIF(q->>'calendarDate', '')::DATE,
                title = COALESCE(q->>'title', ''),
                notes = COALESCE(q->>'notes', ''),
                time_zone = NULLIF(q->>'timeZone', ''),
                updated_at = clock_timestamp()
            WHERE id = day_id AND trip_id = target;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        END IF;
        UPDATE travel_planner.trips SET updated_at = clock_timestamp()
            WHERE id = target;
        UPDATE account_platform.resources SET version = version + 1
            WHERE id = target;
        PERFORM travel_planner.log_history(target, actor, 'day.save',
            'Cập nhật ngày trong lịch trình');
        RETURN target;
    END IF;

    RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END
$_$;

CREATE FUNCTION travel_planner.duplicate_trip(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := NULLIF(q->>'id', '')::UUID;
    t travel_planner.trips%ROWTYPE;
    copy_dest BOOLEAN := COALESCE((q->>'copyDestinations')::BOOLEAN, TRUE);
    copy_itin BOOLEAN := COALESCE((q->>'copyItinerary')::BOOLEAN, (q->>'copyDays')::BOOLEAN, TRUE);
    copy_lists BOOLEAN := COALESCE((q->>'copyChecklists')::BOOLEAN, TRUE);
    copy_notes BOOLEAN := COALESCE((q->>'copyNotes')::BOOLEAN, TRUE);
    new_trip UUID := gen_random_uuid();
    day_map JSONB := '{}'::JSONB;
    old_day record;
    new_day UUID;
    old_act record;
    new_act UUID;
    old_list record;
    new_list UUID;
BEGIN
    IF target IS NULL THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM travel_planner.require_trip_access(h, target, 'read');
    SELECT * INTO t FROM travel_planner.trips WHERE id = target;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    -- Duplicate always starts Private, status=planning, no dates, and never copies
    -- bookings/transport/stays, documents, private refs, visits, calendar events,
    -- actual M07 expenses, media links, or diary/photobook links.
    INSERT INTO account_platform.resources(id, module, kind, owner_id)
    VALUES (new_trip, 'M04', 'trip', actor);
    INSERT INTO travel_planner.trips(
        id, title, description, trip_kind, status, date_certainty,
        tentative_period, start_date, end_date, time_zone, main_currency
    ) VALUES (
        new_trip,
        LEFT(COALESCE(NULLIF(btrim(COALESCE(q->>'title', '')), ''), t.title || ' (Bản sao)'), 200),
        CASE WHEN copy_notes THEN t.description ELSE '' END,
        t.trip_kind,
        'planning',
        'unknown',
        '',
        NULL,
        NULL,
        t.time_zone,
        t.main_currency
    );

    IF copy_dest THEN
        INSERT INTO travel_planner.trip_destinations(trip_id, name, country, region, notes, place_id,
            position)
        SELECT new_trip, d.name, d.country, d.region,
            CASE WHEN copy_notes THEN d.notes ELSE '' END,
            CASE WHEN d.place_id IS NOT NULL AND app_internal.can_read_resource(h, d.place_id) THEN
            d.place_id END,
            row_number() OVER (ORDER BY d.position, d.id)
        FROM travel_planner.trip_destinations d
        WHERE d.trip_id = target
        ORDER BY d.position, d.id;
    END IF;

    IF copy_itin THEN
        FOR old_day IN
        SELECT * FROM travel_planner.trip_days
        WHERE trip_id = target
        ORDER BY day_index, id
        LOOP
            new_day := gen_random_uuid();
            INSERT INTO travel_planner.trip_days(id, trip_id, day_index, calendar_date, title, notes,
                time_zone)
            VALUES (
                new_day, new_trip, old_day.day_index, NULL, old_day.title,
                CASE WHEN copy_notes THEN old_day.notes ELSE '' END,
                old_day.time_zone
            );
            day_map := jsonb_set(day_map, ARRAY[old_day.id::TEXT], to_jsonb(new_day::TEXT));
        END LOOP;

        FOR old_act IN
        SELECT a.*,
            row_number() OVER (PARTITION BY a.day_id ORDER BY a.position, a.id)::INTEGER AS copy_pos
        FROM travel_planner.activities a
        JOIN account_platform.resources r ON r.id = a.id
        WHERE a.trip_id = target
            AND r.deleted_at IS NULL
            AND app_internal.can_read_resource(h, a.id)
        ORDER BY a.day_id NULLS LAST, a.position, a.id
        LOOP
            new_act := gen_random_uuid();
            INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (new_act, 'M04', 'activity', actor);
            INSERT INTO travel_planner.activities(
                id, trip_id, day_id, position, title, activity_type, status,
                time_zone, duration_minutes, place_id, notes,
                estimated_cost, estimated_currency, created_by
            ) VALUES (
                new_act,
                new_trip,
                CASE WHEN old_act.day_id IS NOT NULL THEN (day_map->>old_act.day_id::TEXT)::UUID END,
                old_act.copy_pos,
                old_act.title,
                old_act.activity_type,
                'planned',
                old_act.time_zone,
                old_act.duration_minutes,
                CASE WHEN old_act.place_id IS NOT NULL AND app_internal.can_read_resource(h, old_act.place_id)
                THEN old_act.place_id END,
                CASE WHEN copy_notes THEN old_act.notes ELSE '' END,
                old_act.estimated_cost,
                old_act.estimated_currency,
                actor
            );
        END LOOP;
    END IF;

    IF copy_lists THEN
        FOR old_list IN
        SELECT * FROM travel_planner.checklists
        WHERE trip_id = target
        ORDER BY created_at, id
        LOOP
            new_list := gen_random_uuid();
            INSERT INTO travel_planner.checklists(id, trip_id, kind, title)
            VALUES (new_list, new_trip, old_list.kind, old_list.title);
            INSERT INTO travel_planner.checklist_items(
                checklist_id, title, category, quantity, notes,
                assignee_id, due_date, related_id, is_done, is_deleted, version
            )
            SELECT new_list, i.title, i.category, i.quantity,
                CASE WHEN copy_notes THEN i.notes ELSE '' END,
                NULL, NULL, NULL, FALSE, FALSE, 1
            FROM travel_planner.checklist_items i
            WHERE i.checklist_id = old_list.id AND NOT i.is_deleted
            ORDER BY i.created_at, i.id;
        END LOOP;
    END IF;

    PERFORM travel_planner.log_history(new_trip, actor, 'trip.duplicate',
        'Nhân bản từ chuyến đi trước (không sao chép chi phí thực tế, lượt ghé, đặt chỗ, tài liệu riêng hay sự kiện Lịch)',
        jsonb_build_object(
        'sourceTripId', target,
        'copyDestinations', copy_dest,
        'copyItinerary', copy_itin,
        'copyChecklists', copy_lists,
        'copyNotes', copy_notes
    ));
    RETURN new_trip;
END
$$;

CREATE FUNCTION travel_planner.export_trip(h TEXT, job UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    t travel_planner.trips%ROWTYPE;
    itinerary JSONB;
BEGIN
    SELECT p.* INTO t FROM travel_planner.export_requests x
    JOIN account_platform.export_jobs j ON j.id = x.job_id
    JOIN travel_planner.trips p ON p.id = x.trip_id
    WHERE x.job_id = job AND j.account_id = app_internal.session_actor(h)
        AND j.status = 'completed' AND app_internal.can_read_resource(h, p.id);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    itinerary := travel_planner.read_itinerary(h, t.id);
    RETURN jsonb_build_object(
        'format', 'ourspace.trip.v1', 'generatedAt', statement_timestamp(),
        'scope',
        'Dữ liệu và liên kết theo quyền hiện tại. Không gồm tệp gốc, tài liệu và mã đặt chỗ.',
        'trip', travel_planner.trip_card(h, t)-'partner'-'grant'-'ownerId',
        'days', itinerary->'days',
        'activities', COALESCE((SELECT jsonb_agg((a-'participants') #- '{calendarLink,event,review}'
        ORDER BY pos)
        FROM jsonb_array_elements(itinerary->'activities') WITH ORDINALITY r(a, pos)), '[]'),
        'services', COALESCE((SELECT jsonb_agg(s-'private_reference'
        ORDER BY pos)
        FROM jsonb_array_elements(travel_planner.read_services(h, t.id)->'services') WITH ORDINALITY
        r(s, pos)), '[]'),
        'checklists', COALESCE((SELECT jsonb_agg(to_jsonb(c) || jsonb_build_object('items', COALESCE
        ((
        SELECT jsonb_agg((to_jsonb(i)-'assignee_id'-'related_id') || jsonb_build_object(
        'related_id', CASE WHEN app_internal.can_read_resource(h, i.related_id) THEN i.related_id
        END)
        ORDER BY i.created_at, i.id)
        FROM travel_planner.checklist_items i WHERE i.checklist_id = c.id
        AND NOT i.is_deleted), '[]'))
        ORDER BY c.created_at, c.id) FROM travel_planner.checklists c
        WHERE c.trip_id = t.id), '[]'),
        'budget', travel_planner.trip_budget(h, t.id),
        'recap', travel_planner.recap(h, t.id)
    );
END
$$;

CREATE FUNCTION travel_planner.log_history(
    p_trip UUID,
    p_actor UUID,
    p_action TEXT,
    p_summary TEXT,
    p_details JSONB DEFAULT '{}'::JSONB
)
RETURNS void
LANGUAGE sql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    INSERT INTO travel_planner.trip_history(trip_id, actor_id, action, summary, details)
    VALUES (p_trip, p_actor, p_action, LEFT(p_summary, 400), COALESCE(p_details, '{}'::JSONB));
$$;

CREATE FUNCTION travel_planner.purge_trip(trip UUID, actor UUID)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    ids UUID[];
    link record;
    command UUID;
BEGIN
    ids := ARRAY(SELECT trip UNION SELECT id FROM travel_planner.activities
        WHERE trip_id = trip
        UNION SELECT id FROM travel_planner.services WHERE trip_id = trip);
    FOR link IN UPDATE couple_calendar.event_source_links SET state = 'unlinked', version = version+
        1,
        updated_at = clock_timestamp(), updated_by = actor WHERE source_resource_id = ANY(ids)
        AND state <> 'unlinked'
    RETURNING id, version, event_id
    LOOP
        command := gen_random_uuid();
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (actor, command, 'M05', 'calendar.source.unlink', encode(sha256(convert_to(link.id::TEXT,
            'UTF8')), 'hex'), link.id);
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), actor, command, 'M05', 'calendar.source.unlink', link.event_id);
        INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
            source_revision, event_type)
        VALUES (gen_random_uuid(), actor, command, 'M05', link.id, link.version,
            'calendar.source.unlinked');
    END LOOP;
    UPDATE media_library.media_usage_links SET revoked_at = clock_timestamp(), revoked_by = actor
    WHERE consumer_module = 'M04' AND consumer_resource_id = ANY(ids)
        AND revoked_at IS NULL;
    DELETE FROM budget_savings.expense_sources WHERE source_id = ANY(ids);
    DELETE FROM travel_planner.memory_links WHERE trip_id = trip;
    DELETE FROM travel_planner.activity_visit_links WHERE activity_id = ANY(ids);
    DELETE FROM travel_planner.checklist_items WHERE checklist_id IN
    (SELECT id FROM travel_planner.checklists WHERE trip_id = trip);
    DELETE FROM travel_planner.checklists WHERE trip_id = trip;
    DELETE FROM travel_planner.budget_lines WHERE trip_id = trip;
    INSERT INTO travel_planner.document_cleanup(object_key)
    SELECT object_key FROM travel_planner.documents WHERE trip_id = trip;
    DELETE FROM travel_planner.documents WHERE trip_id = trip;
    DELETE FROM travel_planner.service_activities WHERE service_id = ANY(ids)
        OR activity_id = ANY(ids);
    DELETE FROM travel_planner.services WHERE trip_id = trip;
    DELETE FROM travel_planner.trip_stops WHERE trip_id = trip;
    -- Internal itinerary, days, destinations and history cascade. Identity tombstones remain.
    DELETE FROM travel_planner.trips WHERE id = trip;
END
$$;

CREATE FUNCTION travel_planner.read_preparation(h TEXT, trip UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NOT app_internal.can_read_resource(h, trip) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN jsonb_build_object(
        'today', (now() AT TIME ZONE (SELECT time_zone FROM travel_planner.trips
        WHERE id = trip))::DATE,
        'people', (SELECT jsonb_agg(jsonb_build_object('id', p.id, 'name', COALESCE(p.display_name,
        'Người tham gia'))) FROM (
        SELECT r.owner_id id, pr.display_name FROM account_platform.resources r LEFT
        JOIN account_platform.profiles pr ON pr.user_id = r.owner_id
        WHERE r.id = trip
        UNION SELECT g.grantee_id, pr.display_name FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON g.space_id = s.id
        AND s.state = 'active'
        LEFT JOIN account_platform.profiles pr ON pr.user_id = g.grantee_id
        WHERE g.resource_id = trip AND g.revoked_at IS NULL
    ) p),
        'lists', COALESCE((SELECT jsonb_agg(to_jsonb(c) || jsonb_build_object('items', COALESCE((
        SELECT jsonb_agg(to_jsonb(i) ORDER BY i.created_at, i.id) FROM travel_planner.checklist_items
        i
        WHERE i.checklist_id = c.id), '[]'::JSONB)) ORDER BY c.created_at, c.id)
        FROM travel_planner.checklists c WHERE c.trip_id = trip), '[]'::JSONB),
        'templates', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', c.id, 'title', t.title ||
        ' · ' || c.title,
        'items', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', i.id, 'title', i.title)
        ORDER BY i.created_at)
        FROM travel_planner.checklist_items i WHERE i.checklist_id = c.id
        AND NOT i.is_deleted), '[]')))
        FROM travel_planner.checklists c JOIN travel_planner.trips t ON t.id = c.trip_id
        WHERE app_internal.can_read_resource(h, t.id)), '[]'),
        'budget', travel_planner.trip_budget(h, trip),
        'expenses', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title,
        'amount', budget_savings.expense_net_amount(e.id)::TEXT, 'currency', e.currency))
        FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id = e.id
        WHERE r.owner_id = app_internal.session_actor(h) AND e.status = 'confirmed'
        AND app_internal.can_read_resource(h, e.id)), '[]'),
        'targets', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', target, 'title', COALESCE(a.title,
        b.title, 'Chuyến đi')))
        FROM travel_planner.expense_targets(h, trip) target
        LEFT JOIN travel_planner.activities a ON a.id = target LEFT
        JOIN travel_planner.bookings b ON b.id = target), '[]')
    );
END
$$;

CREATE FUNCTION travel_planner.read_trips(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID := NULLIF(q->>'id', '')::UUID;
    view_name TEXT := COALESCE(q->>'view', 'library');
    result JSONB;
    year_filter INTEGER := NULLIF(q->>'year', '')::INTEGER;
    archived_filter BOOLEAN := COALESCE((q->>'archived')::BOOLEAN, FALSE);
    search_text TEXT := lower(btrim(COALESCE(q->>'text', '')));
    status_filter TEXT := NULLIF(q->>'status', '');
    kind_filter TEXT := NULLIF(q->>'kind', '');
    sort_mode TEXT := COALESCE(NULLIF(q->>'sort', ''), 'updated');
    by_filter TEXT := COALESCE(q->>'by', '');
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    IF view_name = 'reschedule_preview' THEN
        RETURN travel_planner.trip_reschedule_preview(
            h,
            target,
            NULLIF(q->>'startDate', '')::DATE,
            NULLIF(q->>'endDate', '')::DATE
        );
    END IF;

    IF view_name = 'detail' OR target IS NOT NULL THEN
        IF target IS NULL THEN
            RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
        END IF;
        SELECT travel_planner.trip_card(h, t) || jsonb_build_object(
            'days', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', d.id,
            'dayIndex', d.day_index,
            'calendarDate', d.calendar_date,
            'title', d.title,
            'notes', d.notes,
            'timeZone', d.time_zone
        ) ORDER BY d.day_index)
            FROM travel_planner.trip_days d WHERE d.trip_id = t.id
        ), '[]'::JSONB),
            'history', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', hi.id,
            'action', hi.action,
            'summary', hi.summary,
            'details', hi.details,
            'recordedAt', hi.recorded_at,
            'actorRole', CASE
            WHEN hi.actor_id = actor THEN 'self'
            WHEN hi.actor_id = r.owner_id THEN 'owner'
            ELSE 'partner'
            END
        ) ORDER BY hi.recorded_at DESC, hi.id DESC)
            FROM (
            SELECT * FROM travel_planner.trip_history
            WHERE trip_id = t.id
            ORDER BY recorded_at DESC, id DESC
            LIMIT 50
        ) hi
        ), '[]'::JSONB)
        ) INTO result
        FROM travel_planner.trips t
        JOIN account_platform.resources r ON r.id = t.id
        WHERE t.id = target AND r.module = 'M04' AND r.kind = 'trip'
            AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, t.id);
        IF result IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN result;
    END IF;

    IF view_name = 'home' THEN
        RETURN jsonb_build_object(
            'nextTrip', (
            SELECT travel_planner.trip_card(h, t)
            FROM travel_planner.trips t
            JOIN account_platform.resources r ON r.id = t.id
            WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
            AND NOT t.is_archived AND t.status IN ('planning', 'ready', 'in_progress')
            AND t.start_date IS NOT NULL AND t.start_date >= CURRENT_DATE
            AND app_internal.can_read_resource(h, t.id)
            ORDER BY t.start_date ASC, t.updated_at DESC LIMIT 1
        ),
            'dreams', COALESCE((
            SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY t.updated_at DESC, t.id)
            FROM (
            SELECT t.* FROM travel_planner.trips t
            JOIN account_platform.resources r ON r.id = t.id
            WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
            AND NOT t.is_archived AND t.status = 'dreaming'
            AND app_internal.can_read_resource(h, t.id)
            ORDER BY t.updated_at DESC, t.id LIMIT 6
        ) t
        ), '[]'::JSONB),
            'planning', COALESCE((
            SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY t.start_date ASC NULLS LAST, t.updated_at
            DESC)
            FROM (
            SELECT t.* FROM travel_planner.trips t
            JOIN account_platform.resources r ON r.id = t.id
            WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
            AND NOT t.is_archived AND t.status IN ('planning', 'ready', 'in_progress')
            AND app_internal.can_read_resource(h, t.id)
            ORDER BY t.start_date ASC NULLS LAST, t.updated_at DESC LIMIT 6
        ) t
        ), '[]'::JSONB),
            'completed', COALESCE((
            SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY t.end_date DESC NULLS LAST, t.updated_at
            DESC)
            FROM (
            SELECT t.* FROM travel_planner.trips t
            JOIN account_platform.resources r ON r.id = t.id
            WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
            AND NOT t.is_archived AND t.status = 'completed'
            AND app_internal.can_read_resource(h, t.id)
            ORDER BY t.end_date DESC NULLS LAST, t.updated_at DESC LIMIT 6
        ) t
        ), '[]'::JSONB)
        );
    END IF;

    -- Library / Search view (strictly ACL-filtered before search/count; never searches restricted docs)
    WITH visible AS MATERIALIZED (
        SELECT t.*, r.owner_id, r.created_at AS res_created_at
        FROM travel_planner.trips t
        JOIN account_platform.resources r ON r.id = t.id
        WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(h, t.id)
        AND t.is_archived = archived_filter
        AND (status_filter IS NULL OR
        (status_filter = 'upcoming' AND t.start_date IS NOT NULL AND t.start_date >= CURRENT_DATE
        AND t.status IN ('planning', 'ready'))
        OR (status_filter <> 'upcoming' AND t.status = status_filter))
        AND (kind_filter IS NULL OR t.trip_kind = kind_filter)
        AND (year_filter IS NULL OR (t.start_date IS NOT NULL AND extract(year
        FROM t.start_date)::INT = year_filter))
        AND (by_filter = '' OR (by_filter = 'me') = (r.owner_id = actor))
        AND (search_text = '' OR strpos(lower(concat_ws(' ',
        t.title,
        t.description,
        t.tentative_period,
        (SELECT string_agg(d.name || ' ' || d.country || ' ' || d.region, ' ')
        FROM travel_planner.trip_destinations d WHERE d.trip_id = t.id)
    )), search_text) > 0)
    ), ordered AS (
        SELECT v.*, row_number() OVER (
        ORDER BY
        CASE WHEN sort_mode = 'start' THEN v.start_date END ASC NULLS LAST,
        CASE WHEN sort_mode = 'created' THEN v.res_created_at END DESC,
        CASE WHEN sort_mode = 'title' THEN lower(v.title) END ASC,
        v.updated_at DESC,
        v.id
    ) AS pos
        FROM visible v
    ), page AS (
        SELECT * FROM ordered ORDER BY pos
        LIMIT 24 OFFSET GREATEST(0, COALESCE((q->>'offset')::INT, 0))
    )
    SELECT jsonb_build_object(
        'count', (SELECT count(*)::INT FROM visible),
        'size', 24,
        'trips', COALESCE((
        SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY page.pos)
        FROM page JOIN travel_planner.trips t USING (id)
    ), '[]'::JSONB)
    ) INTO result;
    RETURN result;
EXCEPTION
    WHEN data_exception THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION travel_planner.require_trip_access(
    h TEXT,
    target UUID,
    need TEXT,
    revision BIGINT DEFAULT NULL::BIGINT
)
RETURNS account_platform.resources
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    r account_platform.resources%ROWTYPE;
    actor UUID := app_internal.session_actor(h);
BEGIN
    IF actor IS NULL OR target IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO r FROM account_platform.resources
    WHERE id = target AND module = 'M04' AND kind = 'trip' AND deleted_at IS NULL
    FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(h, target) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    IF actor = r.owner_id AND need NOT IN ('read', 'revoke') THEN
        PERFORM 1 FROM account_platform.couple_spaces s
        JOIN account_platform.resource_grants g ON g.space_id = s.id
        WHERE g.resource_id = target AND g.revoked_at IS NULL FOR SHARE OF s, g;
        IF EXISTS (
            SELECT FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            WHERE g.resource_id = target AND g.revoked_at IS NULL AND s.state <> 'active'
        ) THEN
            RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
        END IF;
    ELSIF actor <> r.owner_id THEN
        PERFORM 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
        WHERE g.resource_id = target AND g.grantee_id = actor AND g.revoked_at IS NULL
            AND (need = 'read' OR (need = 'edit' AND g.role = 'editor'))
        FOR SHARE OF s, g;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF revision IS NOT NULL AND revision <> r.version THEN
        RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
    END IF;
    RETURN r;
END
$$;

CREATE FUNCTION travel_planner.save_trip(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    target UUID := NULLIF(q->>'id', '')::UUID;
    title_val TEXT := btrim(COALESCE(q->>'title', ''));
    desc_val TEXT := COALESCE(q->>'description', '');
    kind_val TEXT := COALESCE(NULLIF(q->>'tripKind', ''), 'custom');
    status_val TEXT := COALESCE(NULLIF(q->>'status', ''), 'dreaming');
    certainty_val TEXT := COALESCE(NULLIF(q->>'dateCertainty', ''), 'unknown');
    tentative_val TEXT := btrim(COALESCE(q->>'tentativePeriod', ''));
    start_val DATE := NULLIF(q->>'startDate', '')::DATE;
    end_val DATE := NULLIF(q->>'endDate', '')::DATE;
    tz_val TEXT := COALESCE(NULLIF(q->>'timeZone', ''), 'Asia/Ho_Chi_Minh');
    curr_val TEXT := NULLIF(upper(btrim(COALESCE(q->>'mainCurrency', ''))), '');
    visibility TEXT := COALESCE(NULLIF(q->>'visibility', ''), 'private');
    dest_item JSONB;
    pos INTEGER := 0;
    opt record;
    existing travel_planner.trips%ROWTYPE;
    base JSONB := q->'base';
    changed TEXT[] := '{}';
    conflicts TEXT[] := '{}';
    next_title TEXT;
    next_desc TEXT;
    next_kind TEXT;
    next_certainty TEXT;
    next_tentative TEXT;
    next_tz TEXT;
    next_curr TEXT;
    day_idx INTEGER;
    total_days INTEGER;
BEGIN
    IF length(title_val) = 0 OR length(title_val) > 200 OR title_val !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'invalid title' USING ERRCODE = '22023';
    END IF;
    IF length(desc_val) > 4000 OR length(tentative_val) > 120 THEN
        RAISE EXCEPTION 'invalid text length' USING ERRCODE = '22023';
    END IF;
    IF NOT travel_planner.validate_timezone(tz_val) THEN
        RAISE EXCEPTION 'invalid timezone' USING ERRCODE = '22023';
    END IF;
    IF curr_val IS NOT NULL AND curr_val !~ '^[A-Z]{3}$' THEN
        RAISE EXCEPTION 'invalid currency' USING ERRCODE = '22023';
    END IF;
    IF certainty_val NOT IN ('unknown', 'tentative', 'confirmed') THEN
        RAISE EXCEPTION 'invalid date certainty' USING ERRCODE = '22023';
    END IF;
    IF start_val IS NOT NULL AND end_val IS NOT NULL AND end_val < start_val THEN
        RAISE EXCEPTION 'end date before start date' USING ERRCODE = '22023';
    END IF;
    IF certainty_val = 'confirmed' AND (start_val IS NULL OR end_val IS NULL) THEN
        RAISE EXCEPTION 'confirmed dates required' USING ERRCODE = '22023';
    END IF;

    IF target IS NULL THEN
        IF status_val NOT IN ('dreaming', 'planning') THEN
            RAISE EXCEPTION 'invalid initial status' USING ERRCODE = '22023';
        END IF;
        IF visibility NOT IN ('private', 'shared') THEN
            RAISE EXCEPTION 'invalid visibility' USING ERRCODE = '22023';
        END IF;
        IF visibility = 'shared' AND q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        IF certainty_val = 'unknown' THEN
            start_val := NULL;
            end_val := NULL;
            tentative_val := '';
        ELSIF certainty_val = 'tentative' THEN
            start_val := NULL;
            end_val := NULL;
        END IF;
        target := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
        VALUES (target, 'M04', 'trip', actor);
        INSERT INTO travel_planner.trips(
            id, title, description, trip_kind, status, date_certainty,
            tentative_period, start_date, end_date, time_zone, main_currency
        ) VALUES (
            target, title_val, desc_val, kind_val, status_val, certainty_val,
            tentative_val, start_val, end_val, tz_val, curr_val
        );
        IF q ? 'destinations' AND jsonb_typeof(q->'destinations') = 'array' THEN
            FOR dest_item IN SELECT * FROM jsonb_array_elements(q->'destinations') LOOP
                IF length(btrim(COALESCE(dest_item->>'name', ''))) > 0 THEN
                    pos := pos + 1;
                    INSERT INTO travel_planner.trip_destinations(trip_id, name, country, region,
                        notes, position)
                    VALUES (
                        target,
                        btrim(dest_item->>'name'),
                        COALESCE(dest_item->>'country', ''),
                        COALESCE(dest_item->>'region', ''),
                        COALESCE(dest_item->>'notes', ''),
                        pos
                    );
                END IF;
            END LOOP;
        END IF;
        -- Auto-generate logical trip days when confirmed dates are provided (cap 60 days safety)
        IF start_val IS NOT NULL AND end_val IS NOT NULL THEN
            total_days := LEAST(60, (end_val - start_val) + 1);
            FOR day_idx IN 1..total_days LOOP
                INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, time_zone)
                VALUES (target, day_idx, start_val + (day_idx - 1), tz_val);
            END LOOP;
        ELSIF q ? 'initialDays' AND COALESCE((q->>'initialDays')::INT, 0) BETWEEN 1
            AND 30 THEN
            FOR day_idx IN 1..(q->>'initialDays')::INT LOOP
                INSERT INTO travel_planner.trip_days(trip_id, day_index, time_zone)
                VALUES (target, day_idx, tz_val);
            END LOOP;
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
        PERFORM travel_planner.log_history(target, actor, 'trip.create',
            'Tạo chuyến đi: ' || title_val,
            jsonb_build_object('status', status_val, 'dateCertainty', certainty_val));
        RETURN target;
    END IF;

    -- Update existing trip with optional field-level merge (D18)
    PERFORM travel_planner.require_trip_access(
        h, target, 'edit',
        CASE WHEN base IS NOT NULL AND jsonb_typeof(base) = 'object' THEN NULL
        ELSE COALESCE((q->>'version')::BIGINT, 0) END
    );
    SELECT * INTO existing FROM travel_planner.trips WHERE id = target FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    IF base IS NOT NULL AND jsonb_typeof(base) = 'object' THEN
        -- Check field-level conflicts against base snapshot
        IF q ? 'title' AND title_val IS DISTINCT FROM btrim(COALESCE(base->>'title', '')) THEN
            IF existing.title IS DISTINCT FROM btrim(COALESCE(base->>'title', ''))
                AND existing.title IS DISTINCT FROM title_val THEN
                conflicts := array_append(conflicts, 'title');
            ELSE
                next_title := title_val;
                changed := array_append(changed, 'title');
            END IF;
        ELSE
            next_title := existing.title;
        END IF;

        IF q ? 'description' AND desc_val IS DISTINCT FROM COALESCE(base->>'description', '') THEN
            IF existing.description IS DISTINCT FROM COALESCE(base->>'description', '')
                AND existing.description IS DISTINCT FROM desc_val THEN
                conflicts := array_append(conflicts, 'description');
            ELSE
                next_desc := desc_val;
                changed := array_append(changed, 'description');
            END IF;
        ELSE
            next_desc := existing.description;
        END IF;

        IF q ? 'tripKind' AND kind_val IS DISTINCT FROM COALESCE(base->>'tripKind', existing.trip_kind)
            THEN
            IF existing.trip_kind IS DISTINCT FROM COALESCE(base->>'tripKind', existing.trip_kind)
                AND existing.trip_kind IS DISTINCT FROM kind_val THEN
                conflicts := array_append(conflicts, 'tripKind');
            ELSE
                next_kind := kind_val;
                changed := array_append(changed, 'tripKind');
            END IF;
        ELSE
            next_kind := existing.trip_kind;
        END IF;

        IF q ? 'dateCertainty' AND certainty_val IS DISTINCT FROM COALESCE(base->>'dateCertainty',
            existing.date_certainty) THEN
            IF existing.date_certainty IS DISTINCT FROM COALESCE(base->>'dateCertainty', existing.date_certainty)
                AND existing.date_certainty IS DISTINCT FROM certainty_val THEN
                conflicts := array_append(conflicts, 'dateCertainty');
            ELSE
                next_certainty := certainty_val;
                changed := array_append(changed, 'dateCertainty');
            END IF;
        ELSE
            next_certainty := existing.date_certainty;
        END IF;

        IF q ? 'tentativePeriod' AND tentative_val IS DISTINCT FROM btrim(COALESCE(base->>
            'tentativePeriod', '')) THEN
            IF existing.tentative_period IS DISTINCT FROM btrim(COALESCE(base->>'tentativePeriod',
                '')) AND existing.tentative_period IS DISTINCT FROM tentative_val THEN
                conflicts := array_append(conflicts, 'tentativePeriod');
            ELSE
                next_tentative := tentative_val;
                changed := array_append(changed, 'tentativePeriod');
            END IF;
        ELSE
            next_tentative := existing.tentative_period;
        END IF;

        IF q ? 'timeZone' AND tz_val IS DISTINCT FROM COALESCE(base->>'timeZone', existing.time_zone)
            THEN
            IF existing.time_zone IS DISTINCT FROM COALESCE(base->>'timeZone', existing.time_zone)
                AND existing.time_zone IS DISTINCT FROM tz_val THEN
                conflicts := array_append(conflicts, 'timeZone');
            ELSE
                next_tz := tz_val;
                changed := array_append(changed, 'timeZone');
            END IF;
        ELSE
            next_tz := existing.time_zone;
        END IF;

        IF q ? 'mainCurrency' AND curr_val IS DISTINCT FROM NULLIF(upper(COALESCE(base->>
            'mainCurrency', '')), '') THEN
            IF existing.main_currency IS DISTINCT FROM NULLIF(upper(COALESCE(base->>'mainCurrency',
                '')), '') AND existing.main_currency IS DISTINCT FROM curr_val THEN
                conflicts := array_append(conflicts, 'mainCurrency');
            ELSE
                next_curr := curr_val;
                changed := array_append(changed, 'mainCurrency');
            END IF;
        ELSE
            next_curr := existing.main_currency;
        END IF;

        IF cardinality(conflicts) > 0 THEN
            RAISE EXCEPTION 'field conflict: %', array_to_string(conflicts, ',')
                USING ERRCODE = '40001';
        END IF;
    ELSE
        next_title := title_val;
        next_desc := CASE WHEN q ? 'description' THEN desc_val ELSE existing.description END;
        next_kind := CASE WHEN q ? 'tripKind' THEN kind_val ELSE existing.trip_kind END;
        next_certainty := CASE WHEN q ? 'dateCertainty' THEN certainty_val
            ELSE existing.date_certainty END;
        next_tentative := CASE WHEN q ? 'tentativePeriod' THEN tentative_val
            ELSE existing.tentative_period END;
        next_tz := CASE WHEN q ? 'timeZone' THEN tz_val ELSE existing.time_zone END;
        next_curr := CASE WHEN q ? 'mainCurrency' THEN curr_val ELSE existing.main_currency END;
        changed := ARRAY['details'];
    END IF;

    -- Changing confirmed dates MUST go through trip.reschedule for impact preview (D08)
    IF (q ? 'startDate' OR q ? 'endDate') AND (
        (q ? 'startDate' AND start_val IS DISTINCT FROM existing.start_date)
        OR (q ? 'endDate' AND end_val IS DISTINCT FROM existing.end_date)
    ) THEN
        IF existing.start_date IS NOT NULL OR existing.end_date IS NOT NULL THEN
            RAISE EXCEPTION 'use reschedule flow to change dates' USING ERRCODE = '22023';
        END IF;
        UPDATE travel_planner.trips
        SET start_date = start_val, end_date = end_val
        WHERE id = target;
        IF start_val IS NOT NULL AND end_val IS NOT NULL THEN
            total_days := LEAST(60, (end_val - start_val) + 1);
            FOR day_idx IN 1..total_days LOOP
                INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, time_zone)
                VALUES (target, day_idx, start_val + (day_idx - 1), next_tz)
                ON CONFLICT (trip_id, day_index) DO UPDATE
                SET calendar_date = excluded.calendar_date,
                    time_zone = COALESCE(travel_planner.trip_days.time_zone, excluded.time_zone),
                    updated_at = clock_timestamp();
            END LOOP;
        END IF;
    END IF;

    UPDATE travel_planner.trips SET
    title = next_title,
        description = next_desc,
        trip_kind = next_kind,
        date_certainty = next_certainty,
        tentative_period = CASE WHEN next_certainty = 'unknown' THEN ''
        ELSE next_tentative END,
        time_zone = next_tz,
        main_currency = next_curr,
        updated_at = clock_timestamp()
    WHERE id = target;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
    PERFORM travel_planner.log_history(target, actor, 'trip.update',
        'Cập nhật thông tin chuyến đi', jsonb_build_object('fields', changed));
    RETURN target;
END
$_$;

CREATE FUNCTION travel_planner.trash_trip(h TEXT, actor UUID, trip UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    item UUID;
    ids UUID[];
    refs UUID[];
BEGIN
    IF q->>'version' IS NULL THEN
        RAISE EXCEPTION 'invalid version' USING ERRCODE = '22023';
    END IF;
    PERFORM travel_planner.require_trip_access(h, trip, 'owner', (q->>'version')::BIGINT);
    INSERT INTO account_platform.trashed_items(owner_id, source_module, source_type, source_id,
        title_key)
    SELECT actor, 'M04', 'trip', id, title FROM travel_planner.trips
        WHERE id = trip RETURNING id INTO item;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    DELETE FROM travel_planner.trash_contents WHERE item_id IN
    (SELECT id FROM account_platform.trashed_items WHERE source_id = trip
        AND state = 'restored');
    refs := travel_planner.trip_refs(h, trip);
    -- Snapshot only currently live children. Never revive a previously deleted activity.
    WITH removed AS (
        UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version+1
        WHERE module = 'M04' AND deleted_at IS NULL AND (id = trip
        OR id IN (SELECT id FROM travel_planner.activities WHERE trip_id = trip)
        OR id IN (SELECT id FROM travel_planner.services WHERE trip_id = trip))
        RETURNING id
    ) SELECT array_agg(id) INTO ids FROM removed;
    INSERT INTO travel_planner.trash_contents VALUES (item, ids, refs);
    UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
    WHERE revoked_at IS NULL AND resource_id = ANY(ids);
    UPDATE travel_planner.documents SET shared_grant_id = NULL, can_download = FALSE, version =
        version+1
    WHERE trip_id = trip AND shared_grant_id IS NOT NULL;
    DELETE FROM travel_planner.export_requests WHERE trip_id = trip;
    RETURN item;
END
$$;

CREATE FUNCTION travel_planner.trip_access_info(h TEXT, target UUID)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'version', r.version,
        'ownerId', r.owner_id,
        'createdAt', r.created_at,
        'role', CASE
        WHEN r.owner_id = a.actor THEN 'owner'
        ELSE COALESCE((
        SELECT g.role FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.grantee_id = a.actor AND g.revoked_at IS NULL
        ORDER BY g.granted_at DESC LIMIT 1
    ), 'viewer')
        END,
        'frozen', EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state <> 'active'
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL
        AND (r.owner_id = a.actor OR g.grantee_id = a.actor)
    ),
        'grant', CASE WHEN r.owner_id = a.actor THEN (
        SELECT jsonb_build_object(
        'id', g.id,
        'role', g.role,
        'recipientId', g.grantee_id,
        'recipientName', COALESCE(p.display_name, 'Người đồng hành'),
        'spaceId', g.space_id
    )
        FROM account_platform.resource_grants g
        LEFT JOIN account_platform.profiles p ON p.user_id = g.grantee_id
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL
        ORDER BY g.granted_at DESC LIMIT 1
    ) END,
        'partner', CASE WHEN r.owner_id = a.actor THEN (
        SELECT jsonb_build_object(
        'name', COALESCE(recipient_name, 'Người đồng hành'),
        'space', space_id,
        'recipient', recipient_id
    )
        FROM app_internal.resource_sharing_options(h, r.id)
        LIMIT 1
    ) END,
        'isShared', EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL
    )
    )
    FROM account_platform.resources r
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(h) AS actor) a
    WHERE r.id = target AND r.module = 'M04' AND r.kind = 'trip'
        AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, target)
$$;

CREATE FUNCTION travel_planner.trip_library(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    result JSONB;
    year_filter INTEGER := NULLIF(q->>'year', '')::INTEGER;
    archived_filter BOOLEAN := COALESCE((q->>'archived')::BOOLEAN, FALSE);
    search_text TEXT := lower(btrim(COALESCE(q->>'text', '')));
    status_filter TEXT := NULLIF(q->>'status', '');
    kind_filter TEXT := NULLIF(q->>'kind', '');
    sort_mode TEXT := COALESCE(NULLIF(q->>'sort', ''), 'updated');
    by_filter TEXT := COALESCE(q->>'by', '');
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    -- Library / Search view (strictly ACL-filtered before search/count; never searches restricted docs)
    WITH visible AS MATERIALIZED (
        SELECT t.*, r.owner_id, r.created_at AS res_created_at
        FROM travel_planner.trips t
        JOIN account_platform.resources r ON r.id = t.id
        WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(h, t.id)
        AND t.is_archived = archived_filter
        AND (status_filter IS NULL OR
        (status_filter = 'upcoming' AND t.start_date IS NOT NULL AND t.start_date >= CURRENT_DATE
        AND t.status IN ('planning', 'ready'))
        OR (status_filter <> 'upcoming' AND t.status = status_filter))
        AND (kind_filter IS NULL OR t.trip_kind = kind_filter)
        AND (year_filter IS NULL OR (t.start_date IS NOT NULL AND extract(year
        FROM t.start_date)::INT = year_filter))
        AND (by_filter = '' OR (by_filter = 'me') = (r.owner_id = actor))
        AND (NULLIF(q->>'participant', '') IS NULL OR
        (q->>'participant' = 'both') = EXISTS (
        SELECT FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = t.id AND g.revoked_at IS NULL AND s.state = 'active'))
        AND (q->>'goal' IS DISTINCT FROM 'true' OR
        (t.related_goal_id IS NOT NULL AND app_internal.can_read_resource(h, t.related_goal_id)))
        AND (q->>'memories' IS DISTINCT FROM 'true' OR (
        EXISTS (SELECT FROM travel_planner.recap_media(h, t.id))
        OR EXISTS (SELECT FROM travel_planner.recap_diaries(h, t.id))
        OR EXISTS (SELECT FROM travel_planner.visible_visits(h, t.id))
        OR EXISTS (SELECT FROM travel_planner.memory_links l WHERE l.trip_id = t.id
        AND app_internal.can_read_resource(h, l.source_id))))
        AND (search_text = '' OR strpos(lower(concat_ws(' ',
        t.title,
        t.description,
        t.tentative_period,
        (SELECT string_agg(d.name || ' ' || d.country || ' ' || d.region, ' ')
        FROM travel_planner.trip_destinations d WHERE d.trip_id = t.id)
    )), search_text) > 0)
    ), ordered AS (
        SELECT v.*, row_number() OVER (
        ORDER BY
        CASE WHEN sort_mode = 'start' THEN v.start_date END ASC NULLS LAST,
        CASE WHEN sort_mode = 'created' THEN v.res_created_at END DESC,
        CASE WHEN sort_mode = 'title' THEN lower(v.title) END ASC,
        v.updated_at DESC,
        v.id
    ) AS pos
        FROM visible v
    ), page AS (
        SELECT * FROM ordered ORDER BY pos
        LIMIT 24 OFFSET GREATEST(0, COALESCE((q->>'offset')::INT, 0))
    )
    SELECT jsonb_build_object(
        'count', (SELECT count(*)::INT FROM visible),
        'size', 24,
        'trips', COALESCE((
        SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY page.pos)
        FROM page JOIN travel_planner.trips t USING (id)
    ), '[]'::JSONB)
    ) INTO result;
    RETURN result;
EXCEPTION
    WHEN data_exception THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION travel_planner.trip_refs(h TEXT, trip UUID)
RETURNS UUID[]
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH activities AS (
        SELECT a.id, a.place_id FROM travel_planner.activities a
        WHERE a.trip_id = trip AND app_internal.can_read_resource(h, a.id)
    )
    SELECT ARRAY(
        SELECT id FROM (
        SELECT place_id AS id FROM activities
        UNION SELECT place_id FROM travel_planner.trip_destinations
        WHERE trip_id = trip
        UNION SELECT source_id FROM travel_planner.memory_links WHERE trip_id = trip
        UNION SELECT media_id FROM travel_planner.recap_media(h, trip)
        UNION SELECT visit_id FROM travel_planner.visible_visits(h, trip)
        UNION SELECT l.event_id FROM couple_calendar.event_source_links l
        JOIN activities a ON a.id = l.source_resource_id WHERE l.state <> 'unlinked'
        UNION SELECT expense_id FROM budget_savings.expense_sources
        WHERE source_id IN (SELECT travel_planner.expense_targets(h, trip))
    ) refs WHERE id IS NOT NULL AND app_internal.can_read_resource(h, id)
    )
$$;

CREATE FUNCTION travel_planner.trip_card(h TEXT, t travel_planner.trips)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT travel_planner.trip_access_info(h, t.id) || jsonb_build_object(
        'title', t.title,
        'description', t.description,
        'tripKind', t.trip_kind,
        'status', t.status,
        'dateCertainty', t.date_certainty,
        'tentativePeriod', t.tentative_period,
        'startDate', t.start_date,
        'endDate', t.end_date,
        'timeZone', t.time_zone,
        'mainCurrency', t.main_currency,
        'relatedGoalId', CASE
        WHEN t.related_goal_id IS NOT NULL AND app_internal.can_read_resource(h, t.related_goal_id)
        THEN t.related_goal_id
        END,
        'isArchived', t.is_archived,
        'statusChangedAt', t.status_changed_at,
        'createdAt', t.created_at,
        'updatedAt', t.updated_at,
        'destinations', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'id', d.id,
        'name', d.name,
        'country', d.country,
        'region', d.region,
        'notes', d.notes,
        'position', d.position,
        'place', CASE
        WHEN d.place_id IS NULL THEN NULL
        WHEN app_internal.can_read_resource(h, d.place_id) THEN (
        SELECT jsonb_build_object('id', p.id, 'name', p.name)
        FROM food_places.places p WHERE p.id = d.place_id
    )
        ELSE jsonb_build_object('unavailable', TRUE)
        END
    ) ORDER BY d.position, d.id)
        FROM travel_planner.trip_destinations d
        WHERE d.trip_id = t.id
    ), '[]'::JSONB),
        'dayCount', (SELECT count(*)::INT FROM travel_planner.trip_days td
        WHERE td.trip_id = t.id)
    )
$$;
