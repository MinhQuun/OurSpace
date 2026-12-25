-- Stage 08.02: M04 Itinerary Activities, Unscheduled, Timezone/DST/Overnight,
-- M03 Place Picker integration, add_place_stop backward compatibility,
-- grant synchronization with Trip, field-level merge and concurrent reorder.

CREATE TABLE travel_planner.activities (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id) ON DELETE CASCADE,
  day_id uuid REFERENCES travel_planner.trip_days(id) ON DELETE SET NULL,
  position integer NOT NULL CHECK (position > 0),
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 200),
  activity_type text NOT NULL DEFAULT 'custom' CHECK (activity_type IN (
    'place_visit','food','transport','accommodation','entertainment','shopping','free_time','custom'
  )),
  status text NOT NULL DEFAULT 'planned' CHECK (status IN (
    'idea','planned','confirmed','in_progress','completed','skipped','cancelled'
  )),
  time_zone text CHECK (time_zone IS NULL OR length(btrim(time_zone)) BETWEEN 1 AND 100),
  start_local timestamp without time zone,
  start_at timestamptz,
  start_offset_minutes smallint,
  end_local timestamp without time zone,
  end_at timestamptz,
  end_offset_minutes smallint,
  duration_minutes integer CHECK (duration_minutes IS NULL OR duration_minutes > 0),
  place_id uuid REFERENCES food_places.places(id),
  legacy_stop_id uuid REFERENCES travel_planner.trip_stops(id) ON DELETE SET NULL,
  notes text NOT NULL DEFAULT '' CHECK (length(notes) <= 4000),
  estimated_cost numeric(18,2) CHECK (estimated_cost IS NULL OR estimated_cost >= 0),
  estimated_currency text CHECK (estimated_currency IS NULL OR estimated_currency ~ '^[A-Z]{3}$'),
  actual_time_note text NOT NULL DEFAULT '' CHECK (length(actual_time_note) <= 200),
  completion_note text NOT NULL DEFAULT '' CHECK (length(completion_note) <= 2000),
  participants jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(participants) = 'array'),
  created_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (end_at IS NULL OR start_at IS NULL OR end_at > start_at)
);

CREATE INDEX activities_by_trip_day ON travel_planner.activities(trip_id, day_id, position, id);
CREATE INDEX activities_by_place ON travel_planner.activities(place_id) WHERE place_id IS NOT NULL;
CREATE INDEX activities_by_legacy_stop ON travel_planner.activities(legacy_stop_id) WHERE legacy_stop_id IS NOT NULL;

ALTER TABLE travel_planner.activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.activities FORCE ROW LEVEL SECURITY;
REVOKE ALL ON travel_planner.activities FROM PUBLIC;

INSERT INTO app_internal.resource_role_policies(module, kind, role) VALUES
  ('M04', 'activity', 'viewer'),
  ('M04', 'activity', 'commenter'),
  ('M04', 'activity', 'editor')
ON CONFLICT (module, kind, role) DO NOTHING;

-- Mirror active Trip grant onto a child resource owned by the same Trip owner.
CREATE FUNCTION travel_planner.sync_child_grants_from_trip(
  p_trip uuid,
  p_child uuid
) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  g record;
BEGIN
  UPDATE account_platform.resource_grants cg
    SET revoked_at = clock_timestamp()
    WHERE cg.resource_id = p_child AND cg.revoked_at IS NULL
      AND NOT EXISTS (
        SELECT FROM account_platform.resource_grants tg
        JOIN account_platform.couple_spaces s ON s.id = tg.space_id AND s.state = 'active'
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
END $$;

CREATE FUNCTION travel_planner.sync_all_trip_children_grants(p_trip uuid)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  a record;
BEGIN
  FOR a IN SELECT x.id FROM travel_planner.activities x JOIN account_platform.resources r ON r.id=x.id WHERE x.trip_id = p_trip AND r.deleted_at IS NULL LOOP
    PERFORM travel_planner.sync_child_grants_from_trip(p_trip, a.id);
  END LOOP;
  IF to_regclass('travel_planner.bookings') IS NOT NULL THEN
    FOR a IN EXECUTE 'SELECT id FROM travel_planner.bookings WHERE trip_id = $1' USING p_trip LOOP
      PERFORM travel_planner.sync_child_grants_from_trip(p_trip, a.id);
    END LOOP;
  END IF;
END $$;

-- Preserve 0336 M03 contract verbatim AND materialize an Unscheduled M04 Activity.
CREATE OR REPLACE FUNCTION travel_planner.add_place_stop(h text, trip uuid, place uuid, note text)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  trip_owner uuid;
  result uuid;
  pos integer;
  act_id uuid;
  act_pos integer;
BEGIN
  PERFORM travel_planner.require_trip_access(h, trip, 'edit');
  IF EXISTS (SELECT FROM travel_planner.trips WHERE id=trip AND (status='cancelled' OR is_archived)) THEN
    RAISE EXCEPTION 'trip unavailable' USING ERRCODE='42501';
  END IF;
  SELECT r.owner_id INTO trip_owner
    FROM account_platform.resources r JOIN travel_planner.trips t ON t.id = r.id
    WHERE r.id = trip AND r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
    FOR UPDATE OF r;
  IF NOT FOUND OR NOT app_internal.can_read_resource(h, trip) OR NOT EXISTS (
    SELECT FROM account_platform.resources r WHERE r.id = trip AND (
      r.owner_id = actor OR EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
        WHERE g.resource_id = trip AND g.grantee_id = actor AND g.role = 'editor' AND g.revoked_at IS NULL
      )
    )
  ) OR NOT EXISTS (
    SELECT FROM account_platform.resources r JOIN food_places.places p ON p.id = r.id
    WHERE r.id = place AND r.module = 'M03' AND r.kind = 'place' AND r.deleted_at IS NULL
      AND NOT p.is_archived AND app_internal.can_read_resource(h, r.id)
  ) THEN
    RAISE EXCEPTION 'trip or place unavailable' USING ERRCODE = '42501';
  END IF;

  SELECT coalesce(max(position), 0) + 1 INTO pos
    FROM travel_planner.trip_stops WHERE trip_id = trip;
  INSERT INTO travel_planner.trip_stops(trip_id, place_id, position, notes)
    VALUES (trip, place, pos, coalesce(note, ''))
    RETURNING id INTO result;

  -- Also create an Unscheduled M04 Activity referencing the same Place ID (never creates a Visit).
  -- Keep the title independent of the Place even after a future revoke.
  SELECT coalesce(max(position), 0) + 1 INTO act_pos
    FROM travel_planner.activities WHERE trip_id = trip AND day_id IS NULL;
  act_id := gen_random_uuid();
  INSERT INTO account_platform.resources(id, module, kind, owner_id)
    VALUES (act_id, 'M04', 'activity', trip_owner);
  INSERT INTO travel_planner.activities(
    id, trip_id, day_id, position, title, activity_type, status,
    place_id, legacy_stop_id, notes, created_by
  ) VALUES (
    act_id, trip, NULL, act_pos, 'Điểm dừng',
    'place_visit', 'planned', place, result, coalesce(note, ''), actor
  );
  PERFORM travel_planner.sync_child_grants_from_trip(trip, act_id);
  UPDATE account_platform.resources SET version = version + 1 WHERE id = trip;
  RETURN result;
END $$;

-- Upgrade stops created before the itinerary existed. Never copy Place metadata.
DO $upgrade$
DECLARE old_stop record; activity uuid;
BEGIN
  FOR old_stop IN
    SELECT s.*, r.owner_id FROM travel_planner.trip_stops s
    JOIN account_platform.resources r ON r.id=s.trip_id AND r.deleted_at IS NULL
  LOOP
    activity := gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id)
      VALUES(activity,'M04','activity',old_stop.owner_id);
    INSERT INTO travel_planner.activities(id,trip_id,position,title,activity_type,place_id,legacy_stop_id,notes,created_by)
      VALUES(activity,old_stop.trip_id,old_stop.position,'Điểm dừng','place_visit',old_stop.place_id,
        old_stop.id,coalesce(old_stop.notes,''),old_stop.owner_id);
    PERFORM travel_planner.sync_child_grants_from_trip(old_stop.trip_id,activity);
  END LOOP;
END $upgrade$;

CREATE FUNCTION travel_planner.activity_card(h text, a travel_planner.activities)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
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
          'address', coalesce(p.details->>'address', ''),
          'area', coalesce(p.details->>'area', ''),
          'coordinates', coalesce(p.details->>'coordinates', ''),
          'mapUrl', coalesce(p.details->>'map', ''),
          'archived', p.is_archived
        )
        FROM food_places.places p
        JOIN account_platform.resources pr ON pr.id = p.id
        WHERE p.id = a.place_id AND pr.deleted_at IS NULL
      )
      ELSE jsonb_build_object('unavailable', true)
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
        ) ELSE jsonb_build_object('unavailable', true) END
      )
      FROM couple_calendar.event_source_links l
      JOIN couple_calendar.events e ON e.id = l.event_id
      WHERE l.source_resource_id = a.id AND l.purpose = 'calendar' AND l.scope = 'event'
        AND app_internal.can_read_resource(h, e.id)
        AND l.state IN ('linked','pending_sync','conflict')
      ORDER BY l.created_at DESC LIMIT 1
    )
  )
  FROM account_platform.resources r
  WHERE r.id = a.id
$$;

CREATE FUNCTION travel_planner.read_itinerary(h text, p_trip uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  days_json jsonb;
  acts_json jsonb;
  overlaps_json jsonb;
BEGIN
  IF p_trip IS NULL OR NOT app_internal.can_read_resource(h, p_trip) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', d.id,
    'dayIndex', d.day_index,
    'calendarDate', d.calendar_date,
    'title', d.title,
    'notes', d.notes,
    'timeZone', d.time_zone
  ) ORDER BY d.day_index), '[]'::jsonb)
  INTO days_json
  FROM travel_planner.trip_days d WHERE d.trip_id = p_trip;

  SELECT coalesce(jsonb_agg(
    travel_planner.activity_card(h, a)
    ORDER BY (SELECT day_index FROM travel_planner.trip_days WHERE id=a.day_id) NULLS LAST, a.position ASC, a.id ASC
  ), '[]'::jsonb)
  INTO acts_json
  FROM travel_planner.activities a
  JOIN account_platform.resources r ON r.id = a.id
  WHERE a.trip_id = p_trip AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, a.id);

  -- Detect overlapping timed activities without deleting or forbidding them (BR-M04-17 / AC-M04-19)
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'firstId', a1.id, 'firstTitle', a1.title,
    'secondId', a2.id, 'secondTitle', a2.title
  )), '[]'::jsonb)
  INTO overlaps_json
  FROM travel_planner.activities a1
  JOIN travel_planner.activities a2
    ON a1.trip_id = a2.trip_id
    AND a1.id < a2.id
    AND a1.status NOT IN ('cancelled','skipped')
    AND a2.status NOT IN ('cancelled','skipped')
    AND a1.start_at IS NOT NULL AND a2.start_at IS NOT NULL
    AND a1.end_at IS NOT NULL AND a2.end_at IS NOT NULL
    AND (a1.participants='[]' OR a2.participants='[]'
      OR EXISTS (SELECT FROM jsonb_array_elements_text(a1.participants) p WHERE a2.participants ? p.value))
    AND a1.start_at < a2.end_at AND a2.start_at < a1.end_at
  WHERE a1.trip_id = p_trip
    AND app_internal.can_read_resource(h, a1.id)
    AND app_internal.can_read_resource(h, a2.id);

  RETURN jsonb_build_object(
    'days', days_json,
    'activities', acts_json,
    'overlaps', overlaps_json
  );
END $$;

CREATE FUNCTION travel_planner.read_place_options(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  search_text text := lower(btrim(coalesce(q->>'text', '')));
  category_filter text := nullif(q->>'category', '');
BEGIN
  RETURN jsonb_build_object(
    'places', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', p.id,
        'name', p.name,
        'categories', p.categories,
        'address', coalesce(p.details->>'address', ''),
        'area', coalesce(p.details->>'area', ''),
        'coordinates', coalesce(p.details->>'coordinates', ''),
        'isShared', EXISTS (
          SELECT FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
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
    ), '[]'::jsonb)
  );
END $$;

CREATE FUNCTION travel_planner.save_activity(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  trip_id_val uuid := nullif(q->>'tripId', '')::uuid;
  act_id uuid := nullif(q->>'id', '')::uuid;
  day_val uuid := nullif(q->>'dayId', '')::uuid;
  place_val uuid := nullif(q->>'placeId', '')::uuid;
  title_val text := btrim(coalesce(q->>'title', ''));
  type_val text := coalesce(nullif(q->>'activityType', ''), 'custom');
  status_val text := coalesce(nullif(q->>'status', ''), 'planned');
  notes_val text := coalesce(q->>'notes', '');
  cost_val numeric := CASE WHEN q ? 'estimatedCost' AND nullif(q->>'estimatedCost', '') IS NOT NULL
    THEN (q->>'estimatedCost')::numeric END;
  curr_val text := nullif(upper(btrim(coalesce(q->>'estimatedCurrency', ''))), '');
  sched jsonb := q->'schedule';
  t_zone text; s_local timestamp; s_at timestamptz; s_off smallint;
  e_local timestamp; e_at timestamptz; e_off smallint;
  trip_res account_platform.resources%ROWTYPE;
  trip_shared boolean;
  place_shared boolean;
  existing travel_planner.activities%ROWTYPE;
  base jsonb := q->'base';
  conflicts text[] := '{}';
  next_title text; next_notes text; next_type text;
  next_pos integer;
BEGIN
  IF length(title_val) = 0 OR length(title_val) > 200 OR title_val !~ '[^[:space:]]' THEN
    RAISE EXCEPTION 'invalid activity title' USING ERRCODE = '22023';
  END IF;
  IF type_val NOT IN ('place_visit','food','transport','accommodation','entertainment','shopping','free_time','custom') THEN
    RAISE EXCEPTION 'invalid activity type' USING ERRCODE = '22023';
  END IF;
  IF status_val NOT IN ('idea','planned','confirmed','in_progress','completed','skipped','cancelled') THEN
    RAISE EXCEPTION 'invalid activity status' USING ERRCODE = '22023';
  END IF;
  IF curr_val IS NOT NULL AND curr_val !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'invalid currency' USING ERRCODE = '22023';
  END IF;
  IF q ? 'participants' AND (jsonb_typeof(q->'participants') IS DISTINCT FROM 'array'
    OR EXISTS (SELECT FROM jsonb_array_elements_text(q->'participants') p
      WHERE p.value IS NULL OR p.value NOT IN ('owner','partner'))) THEN
    RAISE EXCEPTION 'invalid participants' USING ERRCODE='22023';
  END IF;
  IF cost_val IS NOT NULL AND (cost_val < 0 OR curr_val IS NULL OR cost_val::text='NaN') THEN
    RAISE EXCEPTION 'invalid estimated cost' USING ERRCODE = '22023';
  END IF;

  IF sched IS NOT NULL AND sched <> 'null'::jsonb THEN
    IF sched->0 IS DISTINCT FROM 'false'::jsonb OR app_internal.valid_calendar_schedule(sched) IS NOT TRUE THEN
      RAISE EXCEPTION 'invalid activity time' USING ERRCODE = '22023';
    END IF;
    t_zone := sched->>3;
    s_local := nullif(sched->>4, '')::timestamp;
    s_at := nullif(sched->>5, '')::timestamptz;
    s_off := nullif(sched->>6, '')::smallint;
    e_local := nullif(sched->>7, '')::timestamp;
    e_at := nullif(sched->>8, '')::timestamptz;
    e_off := nullif(sched->>9, '')::smallint;
  ELSIF nullif(q->>'timeZone', '') IS NOT NULL THEN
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
      JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
      WHERE g.resource_id = trip_id_val AND g.revoked_at IS NULL
    ) INTO trip_shared;
    SELECT EXISTS (
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
      WHERE g.resource_id = place_val AND g.revoked_at IS NULL
    ) INTO place_shared;
    IF trip_shared AND NOT place_shared AND q->'confirmPrivatePlace' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'private place confirmation required' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF act_id IS NULL THEN
    act_id := gen_random_uuid();
    SELECT coalesce(max(position), 0) + 1 INTO next_pos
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
      cost_val, curr_val, actor, coalesce(q->'participants','[]'::jsonb), (q->>'durationMinutes')::int
    );
    PERFORM travel_planner.sync_child_grants_from_trip(trip_id_val, act_id);
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = trip_id_val;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = trip_id_val;
    PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.create',
      'Thêm hoạt động: ' || title_val, jsonb_build_object('activityId', act_id));
    RETURN act_id;
  END IF;

  -- Update existing activity with field-level merge (D18)
  SELECT * INTO existing FROM travel_planner.activities
    WHERE id = act_id AND trip_id = trip_id_val FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  PERFORM 1 FROM account_platform.resources WHERE id = act_id AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;

  IF base IS NOT NULL AND jsonb_typeof(base) = 'object' THEN
    IF q ? 'title' AND title_val IS DISTINCT FROM btrim(coalesce(base->>'title', '')) THEN
      IF existing.title IS DISTINCT FROM btrim(coalesce(base->>'title', '')) AND existing.title IS DISTINCT FROM title_val THEN
        conflicts := array_append(conflicts, 'title');
      ELSE next_title := title_val; END IF;
    ELSE next_title := existing.title; END IF;

    IF q ? 'notes' AND notes_val IS DISTINCT FROM coalesce(base->>'notes', '') THEN
      IF existing.notes IS DISTINCT FROM coalesce(base->>'notes', '') AND existing.notes IS DISTINCT FROM notes_val THEN
        conflicts := array_append(conflicts, 'notes');
      ELSE next_notes := notes_val; END IF;
    ELSE next_notes := existing.notes; END IF;

    IF q ? 'activityType' AND type_val IS DISTINCT FROM coalesce(base->>'activityType', existing.activity_type) THEN
      IF existing.activity_type IS DISTINCT FROM coalesce(base->>'activityType', existing.activity_type) AND existing.activity_type IS DISTINCT FROM type_val THEN
        conflicts := array_append(conflicts, 'activityType');
      ELSE next_type := type_val; END IF;
    ELSE next_type := existing.activity_type; END IF;

    -- Compare only fields in the patch. Time and offset form a single unit.
    IF (q ? 'schedule' OR q ? 'clearTime') AND (
      to_char(existing.start_local, 'YYYY-MM-DD"T"HH24:MI') IS DISTINCT FROM base->>'startLocal'
      OR to_char(existing.end_local, 'YYYY-MM-DD"T"HH24:MI') IS DISTINCT FROM base->>'endLocal'
      OR existing.time_zone IS DISTINCT FROM base->>'timeZone'
      OR existing.start_offset_minutes IS DISTINCT FROM (base->>'startOffsetMinutes')::int
      OR existing.end_offset_minutes IS DISTINCT FROM (base->>'endOffsetMinutes')::int
    ) THEN conflicts := array_append(conflicts,'time'); END IF;
    IF (q ? 'dayId' AND existing.day_id IS DISTINCT FROM (base->>'dayId')::uuid)
      OR (q ? 'placeId' AND existing.place_id IS DISTINCT FROM (base->'place'->>'id')::uuid)
      OR (q ? 'estimatedCost' AND existing.estimated_cost IS DISTINCT FROM (base->>'estimatedCost')::numeric)
      OR (q ? 'estimatedCurrency' AND existing.estimated_currency IS DISTINCT FROM base->>'estimatedCurrency')
      OR (q ? 'participants' AND existing.participants IS DISTINCT FROM base->'participants')
      OR (q ? 'durationMinutes' AND existing.duration_minutes IS DISTINCT FROM (base->>'durationMinutes')::integer)
      OR (q ? 'completionNote' AND existing.completion_note IS DISTINCT FROM base->>'completionNote')
      OR (q ? 'actualTimeNote' AND existing.actual_time_note IS DISTINCT FROM base->>'actualTimeNote')
    THEN conflicts := array_append(conflicts,'details'); END IF;

    IF cardinality(conflicts) > 0 THEN
      RAISE EXCEPTION 'activity conflict: %', array_to_string(conflicts, ',') USING ERRCODE = '40001';
    END IF;
  ELSE
    RAISE EXCEPTION 'missing edit base' USING ERRCODE='40001';
  END IF;

  IF q ? 'dayId' AND existing.day_id IS DISTINCT FROM day_val THEN
    SELECT coalesce(max(position),0)+1 INTO next_pos FROM travel_planner.activities
      WHERE trip_id=trip_id_val AND day_id IS NOT DISTINCT FROM day_val;
  END IF;

  UPDATE travel_planner.activities SET
    position = coalesce(next_pos, existing.position),
    participants = coalesce(q->'participants',existing.participants),
    duration_minutes = CASE WHEN q ? 'durationMinutes' THEN (q->>'durationMinutes')::integer ELSE existing.duration_minutes END,
    actual_time_note = coalesce(q->>'actualTimeNote',existing.actual_time_note),
    completion_note = coalesce(q->>'completionNote',existing.completion_note),
    title = next_title,
    notes = next_notes,
    activity_type = next_type,
    day_id = CASE WHEN q ? 'dayId' THEN day_val ELSE existing.day_id END,
    place_id = CASE WHEN q ? 'placeId' THEN place_val ELSE existing.place_id END,
    time_zone = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN t_zone ELSE existing.time_zone END,
    start_local = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN s_local ELSE existing.start_local END,
    start_at = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN s_at ELSE existing.start_at END,
    start_offset_minutes = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN s_off ELSE existing.start_offset_minutes END,
    end_local = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN e_local ELSE existing.end_local END,
    end_at = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN e_at ELSE existing.end_at END,
    end_offset_minutes = CASE WHEN q ? 'schedule' OR q ? 'clearTime' THEN e_off ELSE existing.end_offset_minutes END,
    estimated_cost = CASE WHEN q ? 'estimatedCost' THEN cost_val ELSE existing.estimated_cost END,
    estimated_currency = CASE WHEN q ? 'estimatedCurrency' THEN curr_val ELSE existing.estimated_currency END,
    updated_at = clock_timestamp()
  WHERE id = act_id;
  UPDATE account_platform.resources SET version = version + 1 WHERE id = act_id;
  UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = trip_id_val;
  UPDATE account_platform.resources SET version = version + 1 WHERE id = trip_id_val;
  PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.update',
    'Cập nhật hoạt động: ' || next_title, jsonb_build_object('activityId', act_id));
  RETURN act_id;
END $$;

CREATE FUNCTION travel_planner.change_itinerary(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  op text := q->>'op';
  trip_id_val uuid := nullif(q->>'tripId', '')::uuid;
  act_id uuid := nullif(q->>'id', '')::uuid;
  day_val uuid := nullif(q->>'dayId', '')::uuid;
  existing travel_planner.activities%ROWTYPE;
  new_id uuid;
  next_pos integer;
  ids jsonb;
  elem text;
  idx integer := 0;
  trip_res account_platform.resources%ROWTYPE;
BEGIN
  PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
  IF EXISTS (SELECT FROM travel_planner.trips WHERE id=trip_id_val AND (status='cancelled' OR is_archived)) THEN
    RAISE EXCEPTION 'trip conflict' USING ERRCODE='40001';
  END IF;
  IF act_id IS NOT NULL AND NOT EXISTS (
    SELECT FROM travel_planner.activities a JOIN account_platform.resources r ON r.id=a.id
    WHERE a.id=act_id AND a.trip_id=trip_id_val AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,a.id)
  ) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF op IN ('activity.move','activity.status','activity.delete') AND NOT EXISTS (
    SELECT FROM account_platform.resources WHERE id=act_id AND version=(q->>'version')::bigint
  ) THEN RAISE EXCEPTION 'activity conflict' USING ERRCODE='40001'; END IF;
  IF op = 'activity.save' THEN
    RETURN travel_planner.save_activity(h, actor, q);
  END IF;

  IF op = 'activity.move' THEN
    PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
    SELECT * INTO existing FROM travel_planner.activities
      WHERE id = act_id AND trip_id = trip_id_val FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    IF day_val IS NOT NULL AND NOT EXISTS (
      SELECT FROM travel_planner.trip_days WHERE id = day_val AND trip_id = trip_id_val
    ) THEN RAISE EXCEPTION 'invalid day' USING ERRCODE = '22023'; END IF;
    SELECT coalesce(max(position), 0) + 1 INTO next_pos
      FROM travel_planner.activities WHERE trip_id = trip_id_val AND day_id IS NOT DISTINCT FROM day_val;
    UPDATE travel_planner.activities
      SET day_id = day_val, position = next_pos, updated_at = clock_timestamp()
      WHERE id = act_id;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = act_id;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = trip_id_val;
    PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.move',
      CASE WHEN day_val IS NULL THEN 'Chuyển hoạt động sang Unscheduled: ' || existing.title
        ELSE 'Chuyển ngày hoạt động: ' || existing.title END,
      jsonb_build_object('activityId', act_id, 'dayId', day_val));
    RETURN act_id;
  END IF;

  IF op = 'activity.reorder' THEN
    PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
    ids := q->'ids';
    IF jsonb_typeof(ids) <> 'array' THEN RAISE EXCEPTION 'invalid ids' USING ERRCODE = '22023'; END IF;
    IF jsonb_typeof(ids) IS DISTINCT FROM 'array' OR jsonb_array_length(ids)=0
      OR (SELECT count(DISTINCT value::uuid) FROM jsonb_array_elements_text(ids))<>jsonb_array_length(ids)
      OR jsonb_array_length(ids)<>(SELECT count(*) FROM travel_planner.activities a
        WHERE a.trip_id=trip_id_val AND a.day_id IS NOT DISTINCT FROM day_val
          AND ids ? a.id::text AND app_internal.can_read_resource(h,a.id)) THEN
      RAISE EXCEPTION 'invalid order' USING ERRCODE='22023';
    END IF;
    IF (SELECT jsonb_agg(a.id ORDER BY a.position,a.id) FROM travel_planner.activities a
        WHERE a.trip_id=trip_id_val AND a.day_id IS NOT DISTINCT FROM day_val AND ids ? a.id::text)
        IS DISTINCT FROM q->'baseOrder' THEN
      RAISE EXCEPTION 'order conflict' USING ERRCODE='40001';
    END IF;
    -- Deterministic serialization under trip lock prevents lost items or divergent orders
    FOR elem IN SELECT jsonb_array_elements_text(ids) LOOP
      idx := idx + 1;
      UPDATE travel_planner.activities SET position = idx, updated_at = clock_timestamp()
        WHERE id = elem::uuid AND trip_id = trip_id_val AND day_id IS NOT DISTINCT FROM day_val;
    END LOOP;
    -- Append any newly-added concurrent item not in client's snapshot so nothing is lost
    FOR existing IN
      SELECT * FROM travel_planner.activities
      WHERE trip_id = trip_id_val AND day_id IS NOT DISTINCT FROM day_val
        AND id::text NOT IN (SELECT jsonb_array_elements_text(ids))
      ORDER BY position, created_at, id
    LOOP
      idx := idx + 1;
      UPDATE travel_planner.activities SET position = idx WHERE id = existing.id;
    END LOOP;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = trip_id_val;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = trip_id_val;
    RETURN trip_id_val;
  END IF;

  IF op = 'activity.duplicate' THEN
    trip_res := travel_planner.require_trip_access(h, trip_id_val, 'edit');
    SELECT * INTO existing FROM travel_planner.activities
      WHERE id = act_id AND trip_id = trip_id_val;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    SELECT coalesce(max(position), 0) + 1 INTO next_pos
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
      left(existing.title || ' (Bản sao)', 200),
      existing.activity_type, 'planned',
      CASE WHEN existing.place_id IS NOT NULL AND app_internal.can_read_resource(h, existing.place_id)
        THEN existing.place_id END,
      existing.notes, existing.estimated_cost, existing.estimated_currency, actor
    );
    PERFORM travel_planner.sync_child_grants_from_trip(trip_id_val, new_id);
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = trip_id_val;
    RETURN new_id;
  END IF;

  IF op = 'activity.status' THEN
    PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
    IF q->>'status' NOT IN ('idea','planned','confirmed','in_progress','completed','skipped','cancelled') THEN
      RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
    END IF;
    UPDATE travel_planner.activities
      SET status = q->>'status',
          actual_time_note = coalesce(q->>'actualTimeNote', actual_time_note),
          completion_note = coalesce(q->>'completionNote', completion_note),
          updated_at = clock_timestamp()
      WHERE id = act_id AND trip_id = trip_id_val
      RETURNING * INTO existing;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = act_id;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = trip_id_val;
    PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.status',
      'Trạng thái hoạt động "' || existing.title || '" → ' || (q->>'status'),
      jsonb_build_object('activityId', act_id, 'status', q->>'status', 'visitAutoCreated', false));
    RETURN act_id;
  END IF;

  IF op = 'activity.delete' THEN
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    PERFORM travel_planner.require_trip_access(h, trip_id_val, 'edit');
    SELECT * INTO existing FROM travel_planner.activities
      WHERE id = act_id AND trip_id = trip_id_val FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    -- Soft-delete resource without cascading M03 Place, M02 Media, M05 Event or M07 Expense
    UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
      WHERE resource_id = act_id AND revoked_at IS NULL;
    UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version + 1
      WHERE id = act_id;
    -- Keep the original row for recovery, hidden by resource ACL.
    UPDATE account_platform.resources SET version=version+1 WHERE id=trip_id_val;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = trip_id_val;
    PERFORM travel_planner.log_history(trip_id_val, actor, 'activity.delete',
      'Xóa hoạt động: ' || existing.title || ' (giữ nguyên Place/Media/Event/Expense nguồn)');
    RETURN trip_id_val;
  END IF;

  RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END $$;

-- Extend read/write dispatchers cleanly and mirror grants after trip.grant/trip.revoke
ALTER FUNCTION app_internal.read_travel_planner(text, jsonb) RENAME TO read_travel_planner_0341;
ALTER FUNCTION app_internal.write_travel_planner(text, uuid, jsonb) RENAME TO write_travel_planner_0341;

CREATE FUNCTION app_internal.read_travel_planner(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF q->>'view' = 'itinerary' THEN
    RETURN travel_planner.read_itinerary(h, nullif(q->>'id', '')::uuid);
  END IF;
  IF q->>'view' = 'place_options' THEN
    RETURN travel_planner.read_place_options(h, coalesce(q, '{}'::jsonb));
  END IF;
  RETURN app_internal.read_travel_planner_0341(h, q);
END $$;

CREATE FUNCTION app_internal.write_travel_planner(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  op text := coalesce(q->>'op', '');
  result uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text := encode(sha256(convert_to(q::text, 'UTF8')), 'hex');
BEGIN
  IF op IN ('activity.save','activity.move','activity.reorder','activity.duplicate','activity.status','activity.delete') THEN
    IF cmd IS NULL OR octet_length(q::text)>65536 THEN RAISE EXCEPTION 'invalid command' USING ERRCODE='22023'; END IF;
    IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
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
      IF NOT app_internal.can_read_resource(h, (q->>'tripId')::uuid) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
      END IF;
      RETURN prior.result_ref;
    END IF;
    result := travel_planner.change_itinerary(h, actor, cmd, q);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
      VALUES (actor, cmd, 'M04', op, fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
      VALUES (gen_random_uuid(), actor, cmd, 'M04', op, result);
    RETURN result;
  END IF;

  result := app_internal.write_travel_planner_0341(h, cmd, q);
  IF op IN ('trip.grant','trip.revoke') THEN
    PERFORM travel_planner.sync_all_trip_children_grants(result);
  END IF;
  RETURN result;
EXCEPTION
  WHEN data_exception OR check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA travel_planner FROM PUBLIC;
REVOKE ALL ON FUNCTION
  app_internal.read_travel_planner_0341(text, jsonb),
  app_internal.write_travel_planner_0341(text, uuid, jsonb),
  app_internal.read_travel_planner(text, jsonb),
  app_internal.write_travel_planner(text, uuid, jsonb)
FROM PUBLIC;

DO $runtime$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION
      app_internal.read_travel_planner_0341(text, jsonb),
      app_internal.write_travel_planner_0341(text, uuid, jsonb)
    FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION
      app_internal.read_travel_planner(text, jsonb),
      app_internal.write_travel_planner(text, uuid, jsonb)
    TO ourspace_runtime;
  END IF;
END $runtime$;
