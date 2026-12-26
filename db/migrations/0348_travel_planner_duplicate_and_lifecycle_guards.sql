-- Stage 08.06: Full Trip duplicate options (TP-02 / AC-M04-10 / EX-M04-42),
-- safe destination reordering (D03 / AC-M04-05), and cancelled/archived write guards (EX-M04-39).

CREATE FUNCTION travel_planner.reorder_destinations(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  target uuid := nullif(q->>'id', '')::uuid;
  rev bigint := (q->>'version')::bigint;
  ids jsonb := q->'ids';
  elem text;
  idx integer := 0;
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
  IF (SELECT count(DISTINCT value::uuid) FROM jsonb_array_elements_text(ids)) <> jsonb_array_length(ids)
     OR jsonb_array_length(ids) <> (
       SELECT count(*) FROM travel_planner.trip_destinations d
       WHERE d.trip_id = target AND ids ? d.id::text
     ) THEN
    RAISE EXCEPTION 'invalid ids' USING ERRCODE = '22023';
  END IF;

  FOR elem IN SELECT jsonb_array_elements_text(ids) LOOP
    idx := idx + 1;
    UPDATE travel_planner.trip_destinations
      SET position = idx
      WHERE id = elem::uuid AND trip_id = target;
  END LOOP;

  FOR dest IN
    SELECT id FROM travel_planner.trip_destinations
    WHERE trip_id = target AND id::text NOT IN (SELECT jsonb_array_elements_text(ids))
    ORDER BY position, id
  LOOP
    idx := idx + 1;
    UPDATE travel_planner.trip_destinations
      SET position = idx
      WHERE id = dest.id AND trip_id = target;
  END LOOP;

  UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = target;
  UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
  PERFORM travel_planner.log_history(target, actor, 'destination.reorder',
    'Sắp xếp lại thứ tự điểm đến');
  RETURN target;
END $$;

CREATE FUNCTION travel_planner.duplicate_trip(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  target uuid := nullif(q->>'id', '')::uuid;
  t travel_planner.trips%ROWTYPE;
  copy_dest boolean := coalesce((q->>'copyDestinations')::boolean, true);
  copy_itin boolean := coalesce((q->>'copyItinerary')::boolean, (q->>'copyDays')::boolean, true);
  copy_lists boolean := coalesce((q->>'copyChecklists')::boolean, true);
  copy_notes boolean := coalesce((q->>'copyNotes')::boolean, true);
  new_trip uuid := gen_random_uuid();
  day_map jsonb := '{}'::jsonb;
  old_day record;
  new_day uuid;
  old_act record;
  new_act uuid;
  old_list record;
  new_list uuid;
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
    left(coalesce(nullif(btrim(coalesce(q->>'title', '')), ''), t.title || ' (Bản sao)'), 200),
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
    INSERT INTO travel_planner.trip_destinations(trip_id, name, country, region, notes, place_id, position)
    SELECT new_trip, d.name, d.country, d.region,
           CASE WHEN copy_notes THEN d.notes ELSE '' END,
           CASE WHEN d.place_id IS NOT NULL AND app_internal.can_read_resource(h, d.place_id) THEN d.place_id END,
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
      INSERT INTO travel_planner.trip_days(id, trip_id, day_index, calendar_date, title, notes, time_zone)
      VALUES (
        new_day, new_trip, old_day.day_index, NULL, old_day.title,
        CASE WHEN copy_notes THEN old_day.notes ELSE '' END,
        old_day.time_zone
      );
      day_map := jsonb_set(day_map, ARRAY[old_day.id::text], to_jsonb(new_day::text));
    END LOOP;

    FOR old_act IN
      SELECT a.*,
             row_number() OVER (PARTITION BY a.day_id ORDER BY a.position, a.id)::integer AS copy_pos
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
        CASE WHEN old_act.day_id IS NOT NULL THEN (day_map->>old_act.day_id::text)::uuid END,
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
             NULL, NULL, NULL, false, false, 1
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
END $$;

ALTER FUNCTION app_internal.write_travel_planner(text, uuid, jsonb) RENAME TO write_travel_planner_0347;

CREATE FUNCTION app_internal.write_travel_planner(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  op text := coalesce(q->>'op', '');
  fingerprint text := encode(sha256(convert_to(q::text, 'UTF8')), 'hex');
  prior app_internal.command_receipts%ROWTYPE;
  guard_trip uuid;
  result uuid;
BEGIN
  IF op IN ('trip.duplicate', 'destination.reorder') THEN
    IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    IF cmd IS NULL OR q IS NULL OR octet_length(q::text) > 65536 THEN
      RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::text || cmd::text, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
      AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;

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

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
      VALUES (actor, cmd, 'M04', op, fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
      VALUES (gen_random_uuid(), actor, cmd, 'M04', op, result);
    RETURN result;
  END IF;

  IF op IN ('trip.save', 'trip.reschedule', 'destination.save', 'destination.delete', 'day.save', 'trip.status') THEN
    guard_trip := nullif(q->>'id', '')::uuid;
    IF actor IS NOT NULL AND cmd IS NOT NULL AND guard_trip IS NOT NULL THEN
      PERFORM pg_advisory_xact_lock(hashtextextended('trips:' || actor::text || cmd::text, 0));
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
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA travel_planner FROM PUBLIC;
REVOKE ALL ON FUNCTION
  app_internal.write_travel_planner_0347(text, uuid, jsonb),
  app_internal.write_travel_planner(text, uuid, jsonb)
FROM PUBLIC, ourspace_runtime;
GRANT EXECUTE ON FUNCTION
  app_internal.write_travel_planner(text, uuid, jsonb)
TO ourspace_runtime;
