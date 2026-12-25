-- Stage 08.01: M04 Travel & Trip Planner foundation, lifecycle, destinations,
-- days, history, role ACL (including commenter), duplicate and reschedule impact.
-- Preserves full backward compatibility with 0336 (INSERT INTO travel_planner.trips(id,title)).

ALTER TABLE travel_planner.trips
  ADD COLUMN description text NOT NULL DEFAULT '' CHECK (length(description) <= 4000),
  ADD COLUMN trip_kind text NOT NULL DEFAULT 'custom' CHECK (trip_kind IN (
    'day_trip','weekend','domestic','international','multi_destination','dream','flexible','custom'
  )),
  ADD COLUMN status text NOT NULL DEFAULT 'planning' CHECK (status IN (
    'dreaming','planning','ready','in_progress','completed','cancelled'
  )),
  ADD COLUMN date_certainty text NOT NULL DEFAULT 'unknown' CHECK (date_certainty IN (
    'unknown','tentative','confirmed'
  )),
  ADD COLUMN tentative_period text NOT NULL DEFAULT '' CHECK (length(tentative_period) <= 120),
  ADD COLUMN start_date date,
  ADD COLUMN end_date date,
  ADD COLUMN time_zone text NOT NULL DEFAULT 'Asia/Ho_Chi_Minh' CHECK (length(btrim(time_zone)) BETWEEN 1 AND 100),
  ADD COLUMN main_currency text CHECK (main_currency IS NULL OR main_currency ~ '^[A-Z]{3}$'),
  ADD COLUMN related_goal_id uuid REFERENCES account_platform.resources(id),
  ADD COLUMN is_archived boolean NOT NULL DEFAULT false,
  ADD COLUMN status_changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  ADD COLUMN created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  ADD COLUMN updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  ADD CONSTRAINT trips_valid_date_range CHECK (
    start_date IS NULL OR end_date IS NULL OR end_date >= start_date
  );

CREATE INDEX IF NOT EXISTS trips_by_updated ON travel_planner.trips(updated_at DESC, id);
CREATE INDEX IF NOT EXISTS trips_by_status ON travel_planner.trips(status, is_archived, start_date);

CREATE TABLE travel_planner.trip_destinations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 160),
  country text NOT NULL DEFAULT '' CHECK (length(country) <= 100),
  region text NOT NULL DEFAULT '' CHECK (length(region) <= 120),
  notes text NOT NULL DEFAULT '' CHECK (length(notes) <= 2000),
  place_id uuid REFERENCES food_places.places(id),
  position integer NOT NULL CHECK (position > 0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX trip_destinations_by_trip ON travel_planner.trip_destinations(trip_id, position, id);

CREATE TABLE travel_planner.trip_days (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id) ON DELETE CASCADE,
  day_index integer NOT NULL CHECK (day_index > 0),
  calendar_date date,
  title text NOT NULL DEFAULT '' CHECK (length(title) <= 160),
  notes text NOT NULL DEFAULT '' CHECK (length(notes) <= 4000),
  time_zone text CHECK (time_zone IS NULL OR length(btrim(time_zone)) BETWEEN 1 AND 100),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(trip_id, day_index)
);
CREATE INDEX trip_days_by_trip ON travel_planner.trip_days(trip_id, day_index);

CREATE TABLE travel_planner.trip_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id) ON DELETE CASCADE,
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  action text NOT NULL CHECK (length(btrim(action)) BETWEEN 1 AND 80),
  summary text NOT NULL CHECK (length(btrim(summary)) BETWEEN 1 AND 400),
  details jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(details) = 'object'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX trip_history_by_trip ON travel_planner.trip_history(trip_id, recorded_at DESC, id DESC);

DO $rls$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'travel_planner.trip_destinations',
    'travel_planner.trip_days',
    'travel_planner.trip_history'
  ] LOOP
    EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON %s FROM PUBLIC', t);
  END LOOP;
END $rls$;

INSERT INTO app_internal.resource_role_policies(module, kind, role)
VALUES ('M04', 'trip', 'commenter')
ON CONFLICT (module, kind, role) DO NOTHING;

DO $budget$
DECLARE old_check text;
BEGIN
  SELECT pg_get_expr(conbin, conrelid) INTO STRICT old_check FROM pg_constraint
  WHERE conrelid = 'app_internal.pairing_request_policies'::regclass
    AND conname = 'pairing_request_policies_action_check';
  ALTER TABLE app_internal.pairing_request_policies
    DROP CONSTRAINT pairing_request_policies_action_check;
  EXECUTE format(
    'ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action IN (''trips_read'',''trips_write'',''trip_documents_upload''))',
    old_check
  );
END $budget$;
INSERT INTO app_internal.pairing_request_policies(action, max_requests, window_seconds)
VALUES
  ('trips_read', 240, 60),
  ('trips_write', 120, 60),
  ('trip_documents_upload', 30, 60)
ON CONFLICT (action) DO NOTHING;

-- Internal helpers
CREATE FUNCTION travel_planner.log_history(
  p_trip uuid,
  p_actor uuid,
  p_action text,
  p_summary text,
  p_details jsonb DEFAULT '{}'::jsonb
) RETURNS void LANGUAGE sql SET search_path = pg_catalog, pg_temp AS $$
  INSERT INTO travel_planner.trip_history(trip_id, actor_id, action, summary, details)
  VALUES (p_trip, p_actor, p_action, left(p_summary, 400), coalesce(p_details, '{}'::jsonb));
$$;

CREATE FUNCTION travel_planner.trip_access_info(h text, target uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT jsonb_build_object(
    'id', r.id,
    'version', r.version,
    'ownerId', r.owner_id,
    'createdAt', r.created_at,
    'role', CASE
      WHEN r.owner_id = a.actor THEN 'owner'
      ELSE coalesce((
        SELECT g.role FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.grantee_id = a.actor AND g.revoked_at IS NULL
        ORDER BY g.granted_at DESC LIMIT 1
      ), 'viewer')
    END,
    'frozen', EXISTS(
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state <> 'active'
      WHERE g.resource_id = r.id AND g.revoked_at IS NULL
        AND (r.owner_id = a.actor OR g.grantee_id = a.actor)
    ),
    'grant', CASE WHEN r.owner_id = a.actor THEN (
      SELECT jsonb_build_object(
        'id', g.id,
        'role', g.role,
        'recipientId', g.grantee_id,
        'recipientName', coalesce(p.display_name, 'Người đồng hành'),
        'spaceId', g.space_id
      )
      FROM account_platform.resource_grants g
      LEFT JOIN account_platform.profiles p ON p.user_id = g.grantee_id
      WHERE g.resource_id = r.id AND g.revoked_at IS NULL
      ORDER BY g.granted_at DESC LIMIT 1
    ) END,
    'partner', CASE WHEN r.owner_id = a.actor THEN (
      SELECT jsonb_build_object(
        'name', coalesce(recipient_name, 'Người đồng hành'),
        'space', space_id,
        'recipient', recipient_id
      )
      FROM app_internal.resource_sharing_options(h, r.id)
      LIMIT 1
    ) END,
    'isShared', EXISTS(
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
      WHERE g.resource_id = r.id AND g.revoked_at IS NULL
    )
  )
  FROM account_platform.resources r
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(h) AS actor) a
  WHERE r.id = target AND r.module = 'M04' AND r.kind = 'trip'
    AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, target)
$$;

CREATE FUNCTION travel_planner.require_trip_access(
  h text,
  target uuid,
  need text,
  revision bigint DEFAULT NULL
) RETURNS account_platform.resources LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  r account_platform.resources%ROWTYPE;
  actor uuid := app_internal.session_actor(h);
BEGIN
  IF actor IS NULL OR target IS NULL THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
    AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;

  SELECT * INTO r FROM account_platform.resources
    WHERE id = target AND module = 'M04' AND kind = 'trip' AND deleted_at IS NULL
    FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(h, target) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  IF actor = r.owner_id AND need NOT IN ('read','revoke') THEN
    PERFORM 1 FROM account_platform.couple_spaces s
      JOIN account_platform.resource_grants g ON g.space_id = s.id
      WHERE g.resource_id = target AND g.revoked_at IS NULL FOR SHARE OF s, g;
    IF EXISTS(
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id
      WHERE g.resource_id = target AND g.revoked_at IS NULL AND s.state <> 'active'
    ) THEN
      RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
    END IF;
  ELSIF actor <> r.owner_id THEN
    PERFORM 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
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
END $$;

CREATE FUNCTION travel_planner.trip_card(h text, t travel_planner.trips)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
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
    'destinations', coalesce((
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
          ELSE jsonb_build_object('unavailable', true)
        END
      ) ORDER BY d.position, d.id)
      FROM travel_planner.trip_destinations d
      WHERE d.trip_id = t.id
    ), '[]'::jsonb),
    'dayCount', (SELECT count(*)::int FROM travel_planner.trip_days td WHERE td.trip_id = t.id)
  )
$$;

CREATE FUNCTION travel_planner.trip_reschedule_preview(
  h text,
  p_trip uuid,
  p_new_start date,
  p_new_end date
) RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  t travel_planner.trips%ROWTYPE;
  day_offset integer := 0;
  days_affected integer := 0;
  days_out_of_range integer := 0;
  activities_count integer := 0;
  calendar_links_count integer := 0;
  transport_count integer := 0;
  stays_count integer := 0;
  confirmed_bookings jsonb := '[]'::jsonb;
  checklist_due_count integer := 0;
BEGIN
  IF NOT app_internal.can_read_resource(h, p_trip) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO t FROM travel_planner.trips WHERE id = p_trip;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF p_new_start IS NOT NULL AND p_new_end IS NOT NULL AND p_new_end < p_new_start THEN
    RAISE EXCEPTION 'invalid date range' USING ERRCODE = '22023';
  END IF;
  IF t.start_date IS NOT NULL AND p_new_start IS NOT NULL THEN
    day_offset := (p_new_start - t.start_date);
  END IF;
  SELECT count(*)::int INTO days_affected
    FROM travel_planner.trip_days WHERE trip_id = p_trip AND calendar_date IS NOT NULL;
  IF p_new_start IS NOT NULL AND p_new_end IS NOT NULL THEN
    SELECT count(*)::int INTO days_out_of_range
      FROM travel_planner.trip_days
      WHERE trip_id = p_trip AND calendar_date IS NOT NULL
        AND (calendar_date + day_offset < p_new_start OR calendar_date + day_offset > p_new_end);
  END IF;

  IF to_regclass('travel_planner.activities') IS NOT NULL THEN
    EXECUTE $q$
      SELECT count(*)::int FROM travel_planner.activities a
      WHERE a.trip_id = $1 AND a.day_id IS NOT NULL
        AND app_internal.can_read_resource($2, a.id)
    $q$ INTO activities_count USING p_trip, h;
    EXECUTE $q$
      SELECT count(*)::int FROM couple_calendar.event_source_links l
      JOIN travel_planner.activities a ON a.id = l.source_resource_id
      WHERE a.trip_id = $1 AND l.purpose = 'calendar'
        AND l.state IN ('linked','pending_sync','conflict')
        AND app_internal.can_read_resource($2, a.id)
    $q$ INTO calendar_links_count USING p_trip, h;
  END IF;
  IF to_regclass('travel_planner.transport_legs') IS NOT NULL THEN
    EXECUTE $q$
      SELECT count(*)::int FROM travel_planner.transport_legs
      WHERE trip_id = $1 AND status <> 'cancelled'
    $q$ INTO transport_count USING p_trip;
  END IF;
  IF to_regclass('travel_planner.accommodation_stays') IS NOT NULL THEN
    EXECUTE $q$
      SELECT count(*)::int FROM travel_planner.accommodation_stays
      WHERE trip_id = $1 AND status <> 'cancelled'
    $q$ INTO stays_count USING p_trip;
  END IF;
  IF to_regclass('travel_planner.bookings') IS NOT NULL THEN
    EXECUTE $q$
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', b.id, 'title', b.title, 'status', b.status, 'provider', b.provider
      ) ORDER BY b.title, b.id), '[]'::jsonb)
      FROM travel_planner.bookings b
      WHERE b.trip_id = $1 AND b.status IN ('booked','confirmed')
        AND app_internal.can_read_resource($2, b.id)
    $q$ INTO confirmed_bookings USING p_trip, h;
  END IF;
  IF to_regclass('travel_planner.checklist_items') IS NOT NULL THEN
    EXECUTE $q$
      SELECT count(*)::int FROM travel_planner.checklist_items i
      JOIN travel_planner.checklists c ON c.id = i.checklist_id
      WHERE c.trip_id = $1 AND i.due_date IS NOT NULL AND NOT i.is_deleted
    $q$ INTO checklist_due_count USING p_trip;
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
      THEN 'Booking/vé/phòng đã xác nhận không tự đổi với nhà cung cấp. Vui lòng kiểm tra và đổi thủ công.'
      ELSE 'Thay đổi ngày chuyến đi không tự đổi bất kỳ dịch vụ bên ngoài nào.'
    END
  );
END $$;

CREATE FUNCTION travel_planner.read_trips(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  target uuid := nullif(q->>'id', '')::uuid;
  view_name text := coalesce(q->>'view', 'library');
  result jsonb;
  year_filter integer := nullif(q->>'year', '')::integer;
  archived_filter boolean := coalesce((q->>'archived')::boolean, false);
  search_text text := lower(btrim(coalesce(q->>'text', '')));
  status_filter text := nullif(q->>'status', '');
  kind_filter text := nullif(q->>'kind', '');
  sort_mode text := coalesce(nullif(q->>'sort', ''), 'updated');
  by_filter text := coalesce(q->>'by', '');
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;

  IF view_name = 'reschedule_preview' THEN
    RETURN travel_planner.trip_reschedule_preview(
      h,
      target,
      nullif(q->>'startDate', '')::date,
      nullif(q->>'endDate', '')::date
    );
  END IF;

  IF view_name = 'detail' OR target IS NOT NULL THEN
    IF target IS NULL THEN RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023'; END IF;
    SELECT travel_planner.trip_card(h, t) || jsonb_build_object(
      'days', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'id', d.id,
          'dayIndex', d.day_index,
          'calendarDate', d.calendar_date,
          'title', d.title,
          'notes', d.notes,
          'timeZone', d.time_zone
        ) ORDER BY d.day_index)
        FROM travel_planner.trip_days d WHERE d.trip_id = t.id
      ), '[]'::jsonb),
      'history', coalesce((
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
      ), '[]'::jsonb)
    ) INTO result
    FROM travel_planner.trips t
    JOIN account_platform.resources r ON r.id = t.id
    WHERE t.id = target AND r.module = 'M04' AND r.kind = 'trip'
      AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, t.id);
    IF result IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    RETURN result;
  END IF;

  IF view_name = 'home' THEN
    RETURN jsonb_build_object(
      'nextTrip', (
        SELECT travel_planner.trip_card(h, t)
        FROM travel_planner.trips t
        JOIN account_platform.resources r ON r.id = t.id
        WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
          AND NOT t.is_archived AND t.status IN ('planning','ready','in_progress')
          AND t.start_date IS NOT NULL AND t.start_date >= current_date
          AND app_internal.can_read_resource(h, t.id)
        ORDER BY t.start_date ASC, t.updated_at DESC LIMIT 1
      ),
      'dreams', coalesce((
        SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY t.updated_at DESC, t.id)
        FROM (
          SELECT t.* FROM travel_planner.trips t
          JOIN account_platform.resources r ON r.id = t.id
          WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
            AND NOT t.is_archived AND t.status = 'dreaming'
            AND app_internal.can_read_resource(h, t.id)
          ORDER BY t.updated_at DESC, t.id LIMIT 6
        ) t
      ), '[]'::jsonb),
      'planning', coalesce((
        SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY t.start_date ASC NULLS LAST, t.updated_at DESC)
        FROM (
          SELECT t.* FROM travel_planner.trips t
          JOIN account_platform.resources r ON r.id = t.id
          WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
            AND NOT t.is_archived AND t.status IN ('planning','ready','in_progress')
            AND app_internal.can_read_resource(h, t.id)
          ORDER BY t.start_date ASC NULLS LAST, t.updated_at DESC LIMIT 6
        ) t
      ), '[]'::jsonb),
      'completed', coalesce((
        SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY t.end_date DESC NULLS LAST, t.updated_at DESC)
        FROM (
          SELECT t.* FROM travel_planner.trips t
          JOIN account_platform.resources r ON r.id = t.id
          WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
            AND NOT t.is_archived AND t.status = 'completed'
            AND app_internal.can_read_resource(h, t.id)
          ORDER BY t.end_date DESC NULLS LAST, t.updated_at DESC LIMIT 6
        ) t
      ), '[]'::jsonb)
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
        (status_filter = 'upcoming' AND t.start_date IS NOT NULL AND t.start_date >= current_date
          AND t.status IN ('planning','ready'))
        OR (status_filter <> 'upcoming' AND t.status = status_filter))
      AND (kind_filter IS NULL OR t.trip_kind = kind_filter)
      AND (year_filter IS NULL OR (t.start_date IS NOT NULL AND extract(year FROM t.start_date)::int = year_filter))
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
    LIMIT 24 OFFSET greatest(0, coalesce((q->>'offset')::int, 0))
  )
  SELECT jsonb_build_object(
    'count', (SELECT count(*)::int FROM visible),
    'size', 24,
    'trips', coalesce((
      SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY page.pos)
      FROM page JOIN travel_planner.trips t USING (id)
    ), '[]'::jsonb)
  ) INTO result;
  RETURN result;
EXCEPTION WHEN data_exception THEN
  RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
END $$;

CREATE FUNCTION travel_planner.validate_timezone(tz text)
RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name = tz);
$$;

CREATE FUNCTION travel_planner.save_trip(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  target uuid := nullif(q->>'id', '')::uuid;
  title_val text := btrim(coalesce(q->>'title', ''));
  desc_val text := coalesce(q->>'description', '');
  kind_val text := coalesce(nullif(q->>'tripKind', ''), 'custom');
  status_val text := coalesce(nullif(q->>'status', ''), 'dreaming');
  certainty_val text := coalesce(nullif(q->>'dateCertainty', ''), 'unknown');
  tentative_val text := btrim(coalesce(q->>'tentativePeriod', ''));
  start_val date := nullif(q->>'startDate', '')::date;
  end_val date := nullif(q->>'endDate', '')::date;
  tz_val text := coalesce(nullif(q->>'timeZone', ''), 'Asia/Ho_Chi_Minh');
  curr_val text := nullif(upper(btrim(coalesce(q->>'mainCurrency', ''))), '');
  visibility text := coalesce(nullif(q->>'visibility', ''), 'private');
  dest_item jsonb;
  pos integer := 0;
  opt record;
  existing travel_planner.trips%ROWTYPE;
  base jsonb := q->'base';
  changed text[] := '{}';
  conflicts text[] := '{}';
  next_title text; next_desc text; next_kind text; next_certainty text;
  next_tentative text; next_tz text; next_curr text;
  day_idx integer;
  total_days integer;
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
  IF certainty_val NOT IN ('unknown','tentative','confirmed') THEN
    RAISE EXCEPTION 'invalid date certainty' USING ERRCODE = '22023';
  END IF;
  IF start_val IS NOT NULL AND end_val IS NOT NULL AND end_val < start_val THEN
    RAISE EXCEPTION 'end date before start date' USING ERRCODE = '22023';
  END IF;
  IF certainty_val = 'confirmed' AND (start_val IS NULL OR end_val IS NULL) THEN
    RAISE EXCEPTION 'confirmed dates required' USING ERRCODE = '22023';
  END IF;

  IF target IS NULL THEN
    IF status_val NOT IN ('dreaming','planning') THEN
      RAISE EXCEPTION 'invalid initial status' USING ERRCODE = '22023';
    END IF;
    IF visibility NOT IN ('private','shared') THEN
      RAISE EXCEPTION 'invalid visibility' USING ERRCODE = '22023';
    END IF;
    IF visibility = 'shared' AND q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    IF certainty_val = 'unknown' THEN
      start_val := NULL; end_val := NULL; tentative_val := '';
    ELSIF certainty_val = 'tentative' THEN
      start_val := NULL; end_val := NULL;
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
        IF length(btrim(coalesce(dest_item->>'name', ''))) > 0 THEN
          pos := pos + 1;
          INSERT INTO travel_planner.trip_destinations(trip_id, name, country, region, notes, position)
          VALUES (
            target,
            btrim(dest_item->>'name'),
            coalesce(dest_item->>'country', ''),
            coalesce(dest_item->>'region', ''),
            coalesce(dest_item->>'notes', ''),
            pos
          );
        END IF;
      END LOOP;
    END IF;
    -- Auto-generate logical trip days when confirmed dates are provided (cap 60 days safety)
    IF start_val IS NOT NULL AND end_val IS NOT NULL THEN
      total_days := least(60, (end_val - start_val) + 1);
      FOR day_idx IN 1..total_days LOOP
        INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, time_zone)
        VALUES (target, day_idx, start_val + (day_idx - 1), tz_val);
      END LOOP;
    ELSIF q ? 'initialDays' AND coalesce((q->>'initialDays')::int, 0) BETWEEN 1 AND 30 THEN
      FOR day_idx IN 1..(q->>'initialDays')::int LOOP
        INSERT INTO travel_planner.trip_days(trip_id, day_index, time_zone)
        VALUES (target, day_idx, tz_val);
      END LOOP;
    END IF;
    IF visibility = 'shared' THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
        WHERE role = coalesce(nullif(q->>'role', ''), 'editor') LIMIT 1;
      IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target,
        opt.space_id, opt.recipient_id, opt.role, 1, true);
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
      ELSE coalesce((q->>'version')::bigint, 0) END
  );
  SELECT * INTO existing FROM travel_planner.trips WHERE id = target FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;

  IF base IS NOT NULL AND jsonb_typeof(base) = 'object' THEN
    -- Check field-level conflicts against base snapshot
    IF q ? 'title' AND title_val IS DISTINCT FROM btrim(coalesce(base->>'title', '')) THEN
      IF existing.title IS DISTINCT FROM btrim(coalesce(base->>'title', '')) AND existing.title IS DISTINCT FROM title_val THEN
        conflicts := array_append(conflicts, 'title');
      ELSE next_title := title_val; changed := array_append(changed, 'title'); END IF;
    ELSE next_title := existing.title; END IF;

    IF q ? 'description' AND desc_val IS DISTINCT FROM coalesce(base->>'description', '') THEN
      IF existing.description IS DISTINCT FROM coalesce(base->>'description', '') AND existing.description IS DISTINCT FROM desc_val THEN
        conflicts := array_append(conflicts, 'description');
      ELSE next_desc := desc_val; changed := array_append(changed, 'description'); END IF;
    ELSE next_desc := existing.description; END IF;

    IF q ? 'tripKind' AND kind_val IS DISTINCT FROM coalesce(base->>'tripKind', existing.trip_kind) THEN
      IF existing.trip_kind IS DISTINCT FROM coalesce(base->>'tripKind', existing.trip_kind) AND existing.trip_kind IS DISTINCT FROM kind_val THEN
        conflicts := array_append(conflicts, 'tripKind');
      ELSE next_kind := kind_val; changed := array_append(changed, 'tripKind'); END IF;
    ELSE next_kind := existing.trip_kind; END IF;

    IF q ? 'dateCertainty' AND certainty_val IS DISTINCT FROM coalesce(base->>'dateCertainty', existing.date_certainty) THEN
      IF existing.date_certainty IS DISTINCT FROM coalesce(base->>'dateCertainty', existing.date_certainty) AND existing.date_certainty IS DISTINCT FROM certainty_val THEN
        conflicts := array_append(conflicts, 'dateCertainty');
      ELSE next_certainty := certainty_val; changed := array_append(changed, 'dateCertainty'); END IF;
    ELSE next_certainty := existing.date_certainty; END IF;

    IF q ? 'tentativePeriod' AND tentative_val IS DISTINCT FROM btrim(coalesce(base->>'tentativePeriod', '')) THEN
      IF existing.tentative_period IS DISTINCT FROM btrim(coalesce(base->>'tentativePeriod', '')) AND existing.tentative_period IS DISTINCT FROM tentative_val THEN
        conflicts := array_append(conflicts, 'tentativePeriod');
      ELSE next_tentative := tentative_val; changed := array_append(changed, 'tentativePeriod'); END IF;
    ELSE next_tentative := existing.tentative_period; END IF;

    IF q ? 'timeZone' AND tz_val IS DISTINCT FROM coalesce(base->>'timeZone', existing.time_zone) THEN
      IF existing.time_zone IS DISTINCT FROM coalesce(base->>'timeZone', existing.time_zone) AND existing.time_zone IS DISTINCT FROM tz_val THEN
        conflicts := array_append(conflicts, 'timeZone');
      ELSE next_tz := tz_val; changed := array_append(changed, 'timeZone'); END IF;
    ELSE next_tz := existing.time_zone; END IF;

    IF q ? 'mainCurrency' AND curr_val IS DISTINCT FROM nullif(upper(coalesce(base->>'mainCurrency', '')), '') THEN
      IF existing.main_currency IS DISTINCT FROM nullif(upper(coalesce(base->>'mainCurrency', '')), '') AND existing.main_currency IS DISTINCT FROM curr_val THEN
        conflicts := array_append(conflicts, 'mainCurrency');
      ELSE next_curr := curr_val; changed := array_append(changed, 'mainCurrency'); END IF;
    ELSE next_curr := existing.main_currency; END IF;

    IF cardinality(conflicts) > 0 THEN
      RAISE EXCEPTION 'field conflict: %', array_to_string(conflicts, ',') USING ERRCODE = '40001';
    END IF;
  ELSE
    next_title := title_val;
    next_desc := CASE WHEN q ? 'description' THEN desc_val ELSE existing.description END;
    next_kind := CASE WHEN q ? 'tripKind' THEN kind_val ELSE existing.trip_kind END;
    next_certainty := CASE WHEN q ? 'dateCertainty' THEN certainty_val ELSE existing.date_certainty END;
    next_tentative := CASE WHEN q ? 'tentativePeriod' THEN tentative_val ELSE existing.tentative_period END;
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
      total_days := least(60, (end_val - start_val) + 1);
      FOR day_idx IN 1..total_days LOOP
        INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, time_zone)
        VALUES (target, day_idx, start_val + (day_idx - 1), next_tz)
        ON CONFLICT (trip_id, day_index) DO UPDATE
          SET calendar_date = excluded.calendar_date,
              time_zone = coalesce(travel_planner.trip_days.time_zone, excluded.time_zone),
              updated_at = clock_timestamp();
      END LOOP;
    END IF;
  END IF;

  UPDATE travel_planner.trips SET
    title = next_title,
    description = next_desc,
    trip_kind = next_kind,
    date_certainty = next_certainty,
    tentative_period = CASE WHEN next_certainty = 'unknown' THEN '' ELSE next_tentative END,
    time_zone = next_tz,
    main_currency = next_curr,
    updated_at = clock_timestamp()
  WHERE id = target;
  UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
  PERFORM travel_planner.log_history(target, actor, 'trip.update',
    'Cập nhật thông tin chuyến đi', jsonb_build_object('fields', changed));
  RETURN target;
END $$;

CREATE FUNCTION travel_planner.change_trip(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  op text := q->>'op';
  target uuid := nullif(q->>'id', '')::uuid;
  rev bigint := coalesce((q->>'version')::bigint, 0);
  t travel_planner.trips%ROWTYPE;
  new_status text;
  new_start date;
  new_end date;
  mode text;
  day_offset integer := 0;
  opt record;
  new_trip uuid;
  copy_dest boolean;
  copy_days boolean;
  copy_notes boolean;
  dest_id uuid;
  day_id uuid;
  next_pos integer;
  ids jsonb;
  elem text;
  d_idx integer := 0;
  preview jsonb;
  total_days integer;
  old_day record;
BEGIN
  IF op = 'trip.create' OR op = 'trip.save' THEN
    RETURN travel_planner.save_trip(h, actor, q);
  END IF;

  IF op = 'trip.status' THEN
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    new_status := q->>'status';
    IF new_status NOT IN ('dreaming','planning','ready','in_progress','completed','cancelled') THEN
      RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
    END IF;
    PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
    SELECT * INTO t FROM travel_planner.trips WHERE id = target FOR UPDATE;
    UPDATE travel_planner.trips
      SET status = new_status,
          status_changed_at = clock_timestamp(),
          updated_at = clock_timestamp()
      WHERE id = target;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
    PERFORM travel_planner.log_history(target, actor, 'trip.status',
      'Chuyển trạng thái: ' || t.status || ' → ' || new_status,
      jsonb_build_object('from', t.status, 'to', new_status));
    RETURN target;
  END IF;

  IF op IN ('trip.archive','trip.unarchive') THEN
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    PERFORM travel_planner.require_trip_access(h, target, 'owner', rev);
    UPDATE travel_planner.trips
      SET is_archived = (op = 'trip.archive'), updated_at = clock_timestamp()
      WHERE id = target;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
    PERFORM travel_planner.log_history(target, actor, op,
      CASE WHEN op = 'trip.archive' THEN 'Lưu trữ chuyến đi' ELSE 'Bỏ lưu trữ chuyến đi' END);
    RETURN target;
  END IF;

  IF op = 'trip.duplicate' THEN
    PERFORM travel_planner.require_trip_access(h, target, 'read');
    SELECT * INTO t FROM travel_planner.trips WHERE id = target;
    copy_dest := coalesce((q->>'copyDestinations')::boolean, true);
    copy_days := coalesce((q->>'copyDays')::boolean, true);
    copy_notes := coalesce((q->>'copyNotes')::boolean, true);
    new_trip := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id)
      VALUES (new_trip, 'M04', 'trip', actor);
    -- Duplicate always starts Private, status=planning, never copies actual expenses/visits/bookings/docs/M05 events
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
             d.position
      FROM travel_planner.trip_destinations d WHERE d.trip_id = target
      ORDER BY d.position, d.id;
    END IF;
    IF copy_days THEN
      INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, title, notes, time_zone)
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
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    mode := coalesce(q->>'mode', '');
    IF mode NOT IN ('shift_by_offset','keep_existing') THEN
      RAISE EXCEPTION 'invalid reschedule mode' USING ERRCODE = '22023';
    END IF;
    new_start := nullif(q->>'startDate', '')::date;
    new_end := nullif(q->>'endDate', '')::date;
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
        SELECT * FROM travel_planner.trip_days WHERE trip_id = target AND calendar_date IS NOT NULL
        ORDER BY day_index
      LOOP
        IF (old_day.calendar_date + day_offset) < new_start OR (old_day.calendar_date + day_offset) > new_end THEN
          -- Keep activities by moving them to Unscheduled rather than deleting
          IF to_regclass('travel_planner.activities') IS NOT NULL THEN
            EXECUTE $u$
              UPDATE travel_planner.activities
              SET day_id = NULL, start_local = NULL, start_at = NULL, start_offset_minutes = NULL,
                  end_local = NULL, end_at = NULL, end_offset_minutes = NULL, updated_at = clock_timestamp()
              WHERE trip_id = $1 AND day_id = $2
            $u$ USING target, old_day.id;
          END IF;
          UPDATE travel_planner.trip_days SET calendar_date = NULL, updated_at = clock_timestamp() WHERE id = old_day.id;
        ELSE
          UPDATE travel_planner.trip_days
            SET calendar_date = old_day.calendar_date + day_offset, updated_at = clock_timestamp()
            WHERE id = old_day.id;
        END IF;
      END LOOP;
      -- Flag confirmed bookings for manual provider recheck (D08)
      IF to_regclass('travel_planner.bookings') IS NOT NULL THEN
        EXECUTE $b$
          UPDATE travel_planner.bookings
          SET needs_provider_recheck = true, updated_at = clock_timestamp()
          WHERE trip_id = $1 AND status IN ('booked','confirmed')
        $b$ USING target;
      END IF;
    ELSE
      IF to_regclass('travel_planner.bookings') IS NOT NULL THEN
        EXECUTE $b$
          UPDATE travel_planner.bookings
          SET needs_provider_recheck = true, updated_at = clock_timestamp()
          WHERE trip_id = $1 AND status IN ('booked','confirmed')
        $b$ USING target;
      END IF;
    END IF;
    -- Ensure logical days cover new range when no days existed
    IF (SELECT count(*) FROM travel_planner.trip_days WHERE trip_id = target) = 0 THEN
      total_days := least(60, (new_end - new_start) + 1);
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
    UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
    PERFORM travel_planner.log_history(target, actor, 'trip.reschedule',
      'Dời ngày chuyến đi sang ' || new_start::text || ' → ' || new_end::text || ' (' || mode || ')',
      preview || jsonb_build_object('mode', mode));
    RETURN target;
  END IF;

  IF op IN ('trip.grant','trip.revoke') THEN
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    PERFORM travel_planner.require_trip_access(
      h, target, CASE WHEN op = 'trip.grant' THEN 'owner' ELSE 'revoke' END, rev
    );
    IF op = 'trip.grant' THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
        WHERE role = q->>'role'
          AND space_id = (q->>'space')::uuid
          AND recipient_id = (q->>'recipient')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501'; END IF;
      PERFORM app_internal.issue_resource_grant(
        h, gen_random_uuid(), target, opt.space_id, opt.recipient_id, opt.role, rev, true
      );
      PERFORM travel_planner.log_history(target, actor, 'trip.grant',
        'Chia sẻ chuyến đi với vai trò ' || opt.role,
        jsonb_build_object('role', opt.role));
    ELSE
      PERFORM app_internal.revoke_resource_grant(
        h, gen_random_uuid(), target, (q->>'grant')::uuid, rev, true
      );
      PERFORM travel_planner.log_history(target, actor, 'trip.revoke',
        'Thu hồi quyền truy cập chuyến đi');
    END IF;
    RETURN target;
  END IF;

  IF op = 'destination.save' THEN
    PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
    dest_id := nullif(q->>'destinationId', '')::uuid;
    IF length(btrim(coalesce(q->>'name', ''))) = 0 OR length(btrim(q->>'name')) > 160 THEN
      RAISE EXCEPTION 'invalid destination' USING ERRCODE = '22023';
    END IF;
    IF dest_id IS NULL THEN
      SELECT coalesce(max(position), 0) + 1 INTO next_pos
        FROM travel_planner.trip_destinations WHERE trip_id = target;
      INSERT INTO travel_planner.trip_destinations(trip_id, name, country, region, notes, position)
      VALUES (target, btrim(q->>'name'), coalesce(q->>'country', ''), coalesce(q->>'region', ''),
              coalesce(q->>'notes', ''), next_pos);
    ELSE
      UPDATE travel_planner.trip_destinations
        SET name = btrim(q->>'name'),
            country = coalesce(q->>'country', ''),
            region = coalesce(q->>'region', ''),
            notes = coalesce(q->>'notes', '')
        WHERE id = dest_id AND trip_id = target;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    END IF;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = target;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
    PERFORM travel_planner.log_history(target, actor, 'destination.save',
      'Cập nhật điểm đến: ' || btrim(q->>'name'));
    RETURN target;
  END IF;

  IF op = 'destination.delete' THEN
    PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
    DELETE FROM travel_planner.trip_destinations
      WHERE id = (q->>'destinationId')::uuid AND trip_id = target;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = target;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
    PERFORM travel_planner.log_history(target, actor, 'destination.delete',
      'Gỡ điểm đến khỏi chuyến đi (giữ nguyên lịch trình)');
    RETURN target;
  END IF;

  IF op = 'destination.reorder' THEN
    PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
    ids := q->'ids';
    IF jsonb_typeof(ids) <> 'array' THEN RAISE EXCEPTION 'invalid ids' USING ERRCODE = '22023'; END IF;
    FOR elem IN SELECT jsonb_array_elements_text(ids) LOOP
      d_idx := d_idx + 1;
      UPDATE travel_planner.trip_destinations SET position = d_idx
        WHERE id = elem::uuid AND trip_id = target;
    END LOOP;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = target;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
    RETURN target;
  END IF;

  IF op = 'day.save' THEN
    PERFORM travel_planner.require_trip_access(h, target, 'edit', rev);
    day_id := nullif(q->>'dayId', '')::uuid;
    IF day_id IS NULL THEN
      SELECT coalesce(max(day_index), 0) + 1 INTO next_pos
        FROM travel_planner.trip_days WHERE trip_id = target;
      INSERT INTO travel_planner.trip_days(trip_id, day_index, calendar_date, title, notes, time_zone)
      VALUES (target, next_pos, nullif(q->>'calendarDate', '')::date,
              coalesce(q->>'title', ''), coalesce(q->>'notes', ''),
              nullif(q->>'timeZone', ''));
    ELSE
      UPDATE travel_planner.trip_days
        SET calendar_date = nullif(q->>'calendarDate', '')::date,
            title = coalesce(q->>'title', ''),
            notes = coalesce(q->>'notes', ''),
            time_zone = nullif(q->>'timeZone', ''),
            updated_at = clock_timestamp()
        WHERE id = day_id AND trip_id = target;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    END IF;
    UPDATE travel_planner.trips SET updated_at = clock_timestamp() WHERE id = target;
    UPDATE account_platform.resources SET version = version + 1 WHERE id = target;
    PERFORM travel_planner.log_history(target, actor, 'day.save', 'Cập nhật ngày trong lịch trình');
    RETURN target;
  END IF;

  RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END $$;

CREATE FUNCTION app_internal.read_travel_planner(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  RETURN travel_planner.read_trips(h, coalesce(q, '{}'::jsonb));
END $$;

CREATE FUNCTION app_internal.write_travel_planner(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  target uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text := encode(sha256(convert_to(q::text, 'UTF8')), 'hex');
BEGIN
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

  target := travel_planner.change_trip(h, actor, cmd, q);
  IF NOT EXISTS (
    SELECT FROM account_platform.sessions WHERE account_id = actor AND token_hash = h
      AND expires_at > clock_timestamp() AND revoked_at IS NULL
  ) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, cmd, 'M04', coalesce(q->>'op', 'unknown'), fingerprint, target);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M04', coalesce(q->>'op', 'unknown'), target);
  RETURN target;
EXCEPTION
  WHEN data_exception OR check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA travel_planner FROM PUBLIC;
REVOKE ALL ON FUNCTION
  app_internal.read_travel_planner(text, jsonb),
  app_internal.write_travel_planner(text, uuid, jsonb)
FROM PUBLIC;

DO $runtime$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION
      app_internal.read_travel_planner(text, jsonb),
      app_internal.write_travel_planner(text, uuid, jsonb)
    TO ourspace_runtime;
  END IF;
END $runtime$;
