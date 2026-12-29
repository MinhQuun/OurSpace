-- Stage 13.05: Profile avatar link, Couple Profile cover media & live M05 anniversary link,
-- and per-account Home personalization backed strictly by ACL-filtered domain reads.
-- Covers M10 D08, D19-D21, P0-M10-04, P0-M10-05, QA-04, QA-05, QA-18, REV-0109.

-- 1. Extend Couple Profile & immutable revision history with nullable media & anniversary links.
--    No duplicated anniversary label/date is stored here; reads join couple_calendar.anniversaries live.
ALTER TABLE account_platform.couple_profiles
  ADD COLUMN cover_media_ref uuid,
  ADD COLUMN anniversary_id uuid;

ALTER TABLE account_platform.couple_profile_revisions
  ADD COLUMN cover_media_ref uuid,
  ADD COLUMN anniversary_id uuid;

CREATE OR REPLACE FUNCTION app_internal.record_couple_profile_revision()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
BEGIN
  INSERT INTO account_platform.couple_profile_revisions(
    space_id, version, title, accent, cover_media_ref, anniversary_id, actor_id, recorded_at
  )
  VALUES(
    NEW.space_id, NEW.version, NEW.title, NEW.accent, NEW.cover_media_ref, NEW.anniversary_id,
    NEW.updated_by, NEW.updated_at
  );
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.record_couple_profile_revision() FROM PUBLIC;

-- 2. My Profile avatar helper (M02 ACL + standard non-deleted check).
CREATE FUNCTION app_internal.read_my_avatar_status(p_session_hash text)
RETURNS TABLE(has_avatar_ref boolean, avatar_ref uuid, avatar_accessible boolean)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
  SELECT
    p.avatar_ref IS NOT NULL AS has_avatar_ref,
    CASE
      WHEN p.avatar_ref IS NOT NULL
        AND EXISTS (
          SELECT 1
          FROM account_platform.resources r
          WHERE r.id = p.avatar_ref
            AND r.module = 'M02'
            AND r.kind = 'media'
            AND r.deleted_at IS NULL
            AND r.access_mode = 'standard'
        )
        AND app_internal.can_read_resource(p_session_hash, p.avatar_ref)
      THEN p.avatar_ref
      ELSE NULL
    END AS avatar_ref,
    CASE
      WHEN p.avatar_ref IS NULL THEN false
      ELSE EXISTS (
        SELECT 1
        FROM account_platform.resources r
        WHERE r.id = p.avatar_ref
          AND r.module = 'M02'
          AND r.kind = 'media'
          AND r.deleted_at IS NULL
          AND r.access_mode = 'standard'
      ) AND app_internal.can_read_resource(p_session_hash, p.avatar_ref)
    END AS avatar_accessible
  FROM account_platform.profiles p
  WHERE p.user_id = app_internal.session_actor(p_session_hash);
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_my_avatar_status(text) FROM PUBLIC;

CREATE FUNCTION app_internal.update_my_profile_avatar(
  p_session_hash text,
  p_command uuid,
  p_version bigint,
  p_avatar_ref uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  actor uuid;
  current_profile account_platform.profiles%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  revision bigint;
BEGIN
  IF p_command IS NULL OR p_version IS NULL OR p_version < 1 THEN
    RAISE EXCEPTION 'invalid profile' USING ERRCODE = '22023';
  END IF;
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = actor
      AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO current_profile FROM account_platform.profiles WHERE user_id = actor FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  fingerprint := encode(
    sha256(convert_to(jsonb_build_array(p_version, p_avatar_ref)::text, 'UTF8')),
    'hex'
  );
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
  IF FOUND THEN
    IF prior.module <> 'M10' OR prior.action <> 'profile.avatar.only.update' OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF current_profile.version <> p_version THEN
    RAISE EXCEPTION 'profile conflict' USING ERRCODE = '23505';
  END IF;
  IF p_avatar_ref IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources r
      WHERE r.id = p_avatar_ref
        AND r.module = 'M02'
        AND r.kind = 'media'
        AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
      FOR SHARE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash, p_avatar_ref) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
  END IF;
  UPDATE account_platform.profiles
    SET avatar_ref = p_avatar_ref
    WHERE user_id = actor
    RETURNING version INTO revision;
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES(actor, p_command, 'M10', 'profile.avatar.only.update', fingerprint, actor);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES(gen_random_uuid(), actor, p_command, 'M10', 'profile.avatar.only.update', actor);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
    VALUES(gen_random_uuid(), actor, p_command, 'M10', actor, revision, 'profile.avatar.updated');
  RETURN actor;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.update_my_profile_avatar(text, uuid, bigint, uuid) FROM PUBLIC;

-- 3. Couple Profile extended read (live M02 cover media & M05 anniversary projection) & link update.
CREATE FUNCTION app_internal.read_couple_profile_extended(p_session_hash text, p_space uuid)
RETURNS TABLE(
  space_id uuid,
  title text,
  accent text,
  version bigint,
  updated_by uuid,
  updated_at timestamptz,
  has_cover_media boolean,
  cover_media_ref uuid,
  cover_media_accessible boolean,
  has_anniversary_link boolean,
  anniversary_id uuid,
  anniversary_accessible boolean,
  anniversary_name text,
  anniversary_date text,
  anniversary_timezone text,
  anniversary_feb_29_policy text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
  WITH base AS (
    SELECT
      s.id AS space_id,
      p.title,
      p.accent,
      coalesce(p.version, 0) AS version,
      p.updated_by,
      p.updated_at,
      p.cover_media_ref,
      p.anniversary_id,
      (
        p.cover_media_ref IS NOT NULL
        AND EXISTS (
          SELECT 1
          FROM account_platform.resources mr
          WHERE mr.id = p.cover_media_ref
            AND mr.module = 'M02'
            AND mr.kind = 'media'
            AND mr.deleted_at IS NULL
            AND mr.access_mode = 'standard'
        )
        AND app_internal.can_read_resource(p_session_hash, p.cover_media_ref)
      ) AS cover_ok,
      (
        p.anniversary_id IS NOT NULL
        AND EXISTS (
          SELECT 1
          FROM account_platform.resources ar
          WHERE ar.id = p.anniversary_id
            AND ar.module = 'M05'
            AND ar.kind = 'anniversary'
            AND ar.deleted_at IS NULL
            AND ar.access_mode = 'standard'
        )
        AND app_internal.can_read_resource(p_session_hash, p.anniversary_id)
      ) AS anniv_ok
    FROM account_platform.couple_spaces s
    LEFT JOIN account_platform.couple_profiles p ON p.space_id = s.id
    WHERE s.id = p_space
      AND app_internal.can_read_couple_profile(p_session_hash, s.id)
  )
  SELECT
    b.space_id,
    b.title,
    b.accent,
    b.version,
    b.updated_by,
    b.updated_at,
    b.cover_media_ref IS NOT NULL AS has_cover_media,
    CASE WHEN b.cover_ok THEN b.cover_media_ref ELSE NULL END AS cover_media_ref,
    coalesce(b.cover_ok, false) AS cover_media_accessible,
    b.anniversary_id IS NOT NULL AS has_anniversary_link,
    CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN a.id ELSE NULL END AS anniversary_id,
    coalesce(b.anniv_ok AND a.id IS NOT NULL, false) AS anniversary_accessible,
    CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN a.name ELSE NULL END AS anniversary_name,
    CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN to_char(a.original_date, 'YYYY-MM-DD') ELSE NULL END AS anniversary_date,
    CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN a.reference_timezone ELSE NULL END AS anniversary_timezone,
    CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN a.feb_29_policy ELSE NULL END AS anniversary_feb_29_policy
  FROM base b
  LEFT JOIN couple_calendar.anniversaries a ON b.anniv_ok AND a.id = b.anniversary_id;
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_couple_profile_extended(text, uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.update_couple_profile_links(
  p_session_hash text,
  p_command uuid,
  p_space uuid,
  p_version bigint,
  p_cover_media_ref uuid,
  p_anniversary_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  actor uuid;
  current_version bigint;
  revision bigint;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  IF p_command IS NULL OR p_space IS NULL OR p_version IS NULL OR p_version < 0 THEN
    RAISE EXCEPTION 'invalid profile' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('couple-profile:' || p_space::text, 0));
  actor := app_internal.lock_active_space_write(p_session_hash, p_space);
  fingerprint := encode(
    sha256(
      convert_to(
        jsonb_build_array(p_space, p_version, p_cover_media_ref, p_anniversary_id)::text,
        'UTF8'
      )
    ),
    'hex'
  );
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
  IF FOUND THEN
    IF prior.module <> 'M10' OR prior.action <> 'couple.profile.links.update' OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT version INTO current_version
    FROM account_platform.couple_profiles
    WHERE space_id = p_space
    FOR UPDATE;
  IF coalesce(current_version, 0) <> p_version THEN
    RAISE EXCEPTION 'profile conflict' USING ERRCODE = '23505';
  END IF;
  IF p_cover_media_ref IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources r
      WHERE r.id = p_cover_media_ref
        AND r.module = 'M02'
        AND r.kind = 'media'
        AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
      FOR SHARE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash, p_cover_media_ref) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
  END IF;
  IF p_anniversary_id IS NOT NULL THEN
    PERFORM 1 FROM couple_calendar.anniversaries a
      JOIN account_platform.resources r ON r.id = a.id
      WHERE a.id = p_anniversary_id
        AND r.module = 'M05'
        AND r.kind = 'anniversary'
        AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
      FOR SHARE OF r, a;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash, p_anniversary_id) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
  END IF;
  IF current_version IS NULL THEN
    INSERT INTO account_platform.couple_profiles(space_id, cover_media_ref, anniversary_id, updated_by)
      VALUES(p_space, p_cover_media_ref, p_anniversary_id, actor)
      RETURNING version INTO revision;
  ELSE
    UPDATE account_platform.couple_profiles
      SET cover_media_ref = p_cover_media_ref,
          anniversary_id = p_anniversary_id,
          updated_by = actor
      WHERE space_id = p_space
      RETURNING version INTO revision;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES(actor, p_command, 'M10', 'couple.profile.links.update', fingerprint, p_space);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES(gen_random_uuid(), actor, p_command, 'M10', 'couple.profile.links.update', p_space);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
    VALUES(gen_random_uuid(), actor, p_command, 'M10', p_space, revision, 'couple.profile.links.updated');
  RETURN p_space;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.update_couple_profile_links(text, uuid, uuid, bigint, uuid, uuid) FROM PUBLIC;

-- 4. Per-account Home widget preferences & ACL-filtered live dashboard projection.
CREATE FUNCTION app_internal.valid_home_widgets(p_widgets jsonb)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  seen text[] := ARRAY[]::text[];
  elem jsonb;
  wid text;
  allowed CONSTANT text[] := ARRAY[
    'couple_summary',
    'upcoming_events',
    'recent_memories',
    'goals_progress',
    'unread_notifications'
  ];
BEGIN
  IF p_widgets IS NULL OR jsonb_typeof(p_widgets) <> 'array' THEN
    RETURN false;
  END IF;
  IF jsonb_array_length(p_widgets) < 1 OR jsonb_array_length(p_widgets) > 5 THEN
    RETURN false;
  END IF;
  FOR elem IN SELECT value FROM jsonb_array_elements(p_widgets) LOOP
    IF jsonb_typeof(elem) <> 'object' THEN
      RETURN false;
    END IF;
    IF (SELECT count(*) FROM jsonb_object_keys(elem)) <> 2
       OR NOT (elem ? 'id') OR NOT (elem ? 'enabled') THEN
      RETURN false;
    END IF;
    IF jsonb_typeof(elem->'id') <> 'string' OR jsonb_typeof(elem->'enabled') <> 'boolean' THEN
      RETURN false;
    END IF;
    wid := elem->>'id';
    IF NOT (wid = ANY(allowed)) OR wid = ANY(seen) THEN
      RETURN false;
    END IF;
    seen := array_append(seen, wid);
  END LOOP;
  -- Must specify the full canonical allowlist (reordered + toggled) so no widget silently vanishes.
  RETURN array_length(seen, 1) = array_length(allowed, 1);
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.valid_home_widgets(jsonb) FROM PUBLIC;

CREATE TABLE account_platform.home_widget_preferences (
  user_id uuid PRIMARY KEY REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  widgets jsonb NOT NULL CHECK (app_internal.valid_home_widgets(widgets)),
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE account_platform.home_widget_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_platform.home_widget_preferences FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE account_platform.home_widget_preferences FROM PUBLIC;

CREATE FUNCTION app_internal.update_home_widgets(
  p_session_hash text,
  p_command uuid,
  p_version bigint,
  p_widgets jsonb
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  actor uuid;
  current_version bigint;
  new_version bigint;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  IF p_command IS NULL OR p_version IS NULL OR p_version < 0 OR NOT app_internal.valid_home_widgets(p_widgets) THEN
    RAISE EXCEPTION 'invalid home widgets' USING ERRCODE = '22023';
  END IF;
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = actor
      AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  fingerprint := encode(
    sha256(convert_to(jsonb_build_array(p_version, p_widgets)::text, 'UTF8')),
    'hex'
  );
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
  IF FOUND THEN
    IF prior.module <> 'M10' OR prior.action <> 'home.widgets.update' OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    SELECT version INTO new_version FROM account_platform.home_widget_preferences WHERE user_id = actor;
    RETURN coalesce(new_version, 1);
  END IF;
  SELECT version INTO current_version
    FROM account_platform.home_widget_preferences
    WHERE user_id = actor
    FOR UPDATE;
  IF coalesce(current_version, 0) <> p_version THEN
    RAISE EXCEPTION 'home widgets conflict' USING ERRCODE = '23505';
  END IF;
  IF current_version IS NULL THEN
    INSERT INTO account_platform.home_widget_preferences(user_id, widgets, version, updated_at)
      VALUES(actor, p_widgets, 1, clock_timestamp())
      RETURNING version INTO new_version;
  ELSE
    UPDATE account_platform.home_widget_preferences
      SET widgets = p_widgets,
          version = version + 1,
          updated_at = clock_timestamp()
      WHERE user_id = actor
      RETURNING version INTO new_version;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES(actor, p_command, 'M10', 'home.widgets.update', fingerprint, actor);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES(gen_random_uuid(), actor, p_command, 'M10', 'home.widgets.update', actor);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
    VALUES(gen_random_uuid(), actor, p_command, 'M10', actor, new_version, 'home.widgets.updated');
  RETURN new_version;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.update_home_widgets(text, uuid, bigint, jsonb) FROM PUBLIC;

CREATE FUNCTION app_internal.read_home_dashboard(p_session_hash text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  actor uuid;
  pref_row account_platform.home_widget_preferences%ROWTYPE;
  widgets_cfg jsonb;
  pref_version bigint;
  default_widgets CONSTANT jsonb := '[
    {"id":"couple_summary","enabled":true},
    {"id":"upcoming_events","enabled":true},
    {"id":"recent_memories","enabled":true},
    {"id":"goals_progress","enabled":true},
    {"id":"unread_notifications","enabled":true}
  ]'::jsonb;
  latest_space_id uuid;
  latest_space_state text;
  couple_summary jsonb := NULL;
  upcoming_events jsonb := NULL;
  recent_memories jsonb := NULL;
  goals_progress jsonb := NULL;
  unread_notifications jsonb := NULL;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT * INTO pref_row
    FROM account_platform.home_widget_preferences
    WHERE user_id = actor;
  IF FOUND THEN
    widgets_cfg := pref_row.widgets;
    pref_version := pref_row.version;
  ELSE
    widgets_cfg := default_widgets;
    pref_version := 0;
  END IF;

  SELECT s.id, s.state
    INTO latest_space_id, latest_space_state
    FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships m ON m.space_id = s.id AND m.account_id = actor
    LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
    WHERE s.state = 'active'
       OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > statement_timestamp())
    ORDER BY (s.state = 'active') DESC, s.created_at DESC, s.id DESC
    LIMIT 1;

  -- Widget 1: couple_summary (live read of Space + M02 cover + M05 anniversary)
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(widgets_cfg) w
    WHERE w->>'id' = 'couple_summary' AND (w->>'enabled')::boolean = true
  ) THEN
    IF latest_space_id IS NOT NULL THEN
      SELECT jsonb_build_object(
        'spaceId', r.space_id,
        'spaceState', latest_space_state,
        'title', r.title,
        'accent', r.accent,
        'hasCoverMedia', r.has_cover_media,
        'coverMediaRef', r.cover_media_ref,
        'coverMediaAccessible', r.cover_media_accessible,
        'anniversaryId', r.anniversary_id,
        'anniversaryName', r.anniversary_name,
        'anniversaryDate', r.anniversary_date,
        'anniversaryTimezone', r.anniversary_timezone,
        'anniversaryFeb29Policy', r.anniversary_feb_29_policy
      )
      INTO couple_summary
      FROM app_internal.read_couple_profile_extended(p_session_hash, latest_space_id) r;
    END IF;
    IF couple_summary IS NULL THEN
      couple_summary := jsonb_build_object('spaceId', NULL, 'spaceState', NULL);
    END IF;
  END IF;

  -- Widget 2: upcoming_events (strictly M05 standard non-deleted & readable before count)
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(widgets_cfg) w
    WHERE w->>'id' = 'upcoming_events' AND (w->>'enabled')::boolean = true
  ) THEN
    WITH visible AS (
      SELECT
        e.id, e.title, e.category, e.status, e.is_all_day,
        to_char(e.start_date, 'YYYY-MM-DD') AS start_date,
        to_char(e.end_date, 'YYYY-MM-DD') AS end_date,
        e.start_at, e.time_zone, e.start_date AS sort_date
      FROM couple_calendar.events e
      JOIN account_platform.resources r ON r.id = e.id
      WHERE r.module = 'M05'
        AND r.kind = 'event'
        AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND e.status IN ('tentative', 'confirmed')
        AND coalesce(e.end_date, e.start_date) >= (clock_timestamp() AT TIME ZONE 'UTC')::date - 1
        AND app_internal.can_read_resource(p_session_hash, e.id)
    ),
    top_rows AS (
      SELECT id, title, category, status, is_all_day, start_date, end_date, start_at, time_zone, sort_date
      FROM visible
      ORDER BY sort_date ASC, id ASC
      LIMIT 5
    )
    SELECT jsonb_build_object(
      'totalCount', (SELECT count(*)::integer FROM visible),
      'items', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'id', t.id,
          'title', t.title,
          'category', t.category,
          'status', t.status,
          'isAllDay', t.is_all_day,
          'startDate', t.start_date,
          'endDate', t.end_date,
          'startAt', t.start_at,
          'timeZone', t.time_zone
        ) ORDER BY t.sort_date ASC, t.id ASC)
        FROM top_rows t
      ), '[]'::jsonb)
    )
    INTO upcoming_events;
  END IF;

  -- Widget 3: recent_memories (M01 photobooks + diary + M08 published/draft moments; NO sealed/secret)
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(widgets_cfg) w
    WHERE w->>'id' = 'recent_memories' AND (w->>'enabled')::boolean = true
  ) THEN
    WITH visible AS (
      SELECT
        pb.id,
        'photobook'::text AS kind,
        'M01'::text AS module,
        CASE WHEN owner_or_editor.allowed THEN pb.title ELSE publication.title END AS title,
        CASE WHEN owner_or_editor.allowed THEN pb.status ELSE 'published'::text END AS status,
        CASE WHEN owner_or_editor.allowed THEN pb.updated_at ELSE publication.published_at END AS updated_at,
        '/photobooks'::text AS href
      FROM photobooks.photobooks pb
      JOIN account_platform.resources r ON r.id = pb.id
      LEFT JOIN LATERAL (
        SELECT true AS allowed
        WHERE r.owner_id = actor
          OR EXISTS (
            SELECT 1
            FROM account_platform.resource_grants g
            WHERE g.resource_id = pb.id
              AND g.grantee_id = actor
              AND g.role = 'editor'
              AND g.revoked_at IS NULL
          )
      ) owner_or_editor ON true
      LEFT JOIN photobooks.photobook_publications publication
        ON publication.id = pb.published_publication_id
       AND publication.book_id = pb.id
      WHERE r.module = 'M01'
        AND r.kind = 'photobook'
        AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, pb.id)
        AND (
          (coalesce(owner_or_editor.allowed, false) AND pb.status NOT IN ('archived', 'trashed'))
          OR (
            publication.id IS NOT NULL
            AND pb.status = 'published'
            AND EXISTS (
              SELECT 1
              FROM account_platform.resource_grants g
              WHERE g.resource_id = pb.id
                AND g.grantee_id = actor
                AND g.role IN ('viewer', 'commenter')
                AND g.revoked_at IS NULL
            )
          )
        )
      UNION ALL
      SELECT
        de.id, 'diary'::text AS kind, 'M01'::text AS module,
        coalesce(nullif(btrim(de.title), ''), 'Nhật ký') AS title, de.status, de.updated_at, '/diary'::text AS href
      FROM photobooks.diary_entries de
      JOIN account_platform.resources r ON r.id = de.id AND r.owner_id = de.owner_id
      WHERE r.module = 'M01'
        AND r.kind = 'diary_entry'
        AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND de.status <> 'trashed'
        AND (
          de.owner_id = actor
          OR (
            de.status = 'published'
            AND EXISTS (
              SELECT 1
              FROM account_platform.resource_grants g
              JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
              WHERE g.resource_id = de.id
                AND g.grantee_id = actor
                AND g.role IN ('viewer', 'commenter', 'editor')
                AND g.revoked_at IS NULL
            )
            AND app_internal.can_read_resource(p_session_hash, de.id)
          )
        )
      UNION ALL
      SELECT
        sm.id, 'moment'::text AS kind, 'M08'::text AS module,
        sm.title, sm.state AS status, sm.updated_at, '/special-moments'::text AS href
      FROM special_moments.moments sm
      JOIN account_platform.resources r ON r.id = sm.id
      WHERE r.module = 'M08'
        AND r.kind = 'moment'
        AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND sm.state <> 'archived'
        AND app_internal.can_read_resource(p_session_hash, sm.id)
    ),
    top_rows AS (
      SELECT id, kind, module, title, status, updated_at, href
      FROM visible
      ORDER BY updated_at DESC, id DESC
      LIMIT 6
    )
    SELECT jsonb_build_object(
      'totalCount', (SELECT count(*)::integer FROM visible),
      'items', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'id', t.id,
          'kind', t.kind,
          'module', t.module,
          'title', t.title,
          'status', t.status,
          'updatedAt', t.updated_at,
          'href', t.href
        ) ORDER BY t.updated_at DESC, t.id DESC)
        FROM top_rows t
      ), '[]'::jsonb)
    )
    INTO recent_memories;
  END IF;

  -- Widget 4: goals_progress (M06 goals; linked M03 visits computed live & ACL-filtered)
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(widgets_cfg) w
    WHERE w->>'id' = 'goals_progress' AND (w->>'enabled')::boolean = true
  ) THEN
    WITH visible AS (
      SELECT
        g,
        g.id,
        i.title,
        g.state,
        g.method,
        g.target,
        g.unit,
        g.current_value,
        g.outcome_met,
        to_char(g.deadline_date, 'YYYY-MM-DD') AS deadline_date,
        i.updated_at
      FROM bucket_list.goals g
      JOIN bucket_list.items i ON i.id = g.id
      JOIN account_platform.resources r ON r.id = g.id
      WHERE r.module = 'M06'
        AND r.kind = 'goal'
        AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND NOT i.is_archived
        AND g.state <> 'cancelled'
        AND app_internal.can_read_resource(p_session_hash, g.id)
    ),
    top_rows AS (
      SELECT * FROM visible
      ORDER BY updated_at DESC, id ASC
      LIMIT 5
    )
    SELECT jsonb_build_object(
      'activeCount', (SELECT count(*)::integer FROM visible WHERE state IN ('active', 'draft', 'paused')),
      'completedCount', (SELECT count(*)::integer FROM visible WHERE state = 'completed'),
      'items', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'id', t.id,
          'title', t.title,
          'state', t.state,
          'method', t.method,
          'currentValue', CASE
            WHEN t.method = 'numeric' THEN to_jsonb(t.current_value)
            WHEN t.method = 'linked' THEN lp.progress->'value'
            ELSE NULL
          END,
          'unavailable', CASE
            WHEN t.method = 'linked' THEN coalesce((lp.progress->>'unavailable')::boolean, false)
            ELSE false
          END,
          'target', t.target,
          'unit', t.unit,
          'outcomeMet', CASE WHEN t.method = 'outcome' THEN to_jsonb(t.outcome_met) ELSE NULL END,
          'deadlineDate', t.deadline_date
        ) ORDER BY t.updated_at DESC, t.id ASC)
        FROM top_rows t
        LEFT JOIN LATERAL (
          SELECT CASE WHEN t.method = 'linked' THEN bucket_list.linked_progress(p_session_hash, t.g) END AS progress
        ) lp ON true
      ), '[]'::jsonb)
    )
    INTO goals_progress;
  END IF;

  -- Widget 5: unread_notifications (delegates to ACL-filtered M10 notification readers)
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(widgets_cfg) w
    WHERE w->>'id' = 'unread_notifications' AND (w->>'enabled')::boolean = true
  ) THEN
    SELECT jsonb_build_object(
      'unreadCount', app_internal.unread_notification_count(p_session_hash),
      'items', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'id', n.id,
          'notificationType', n.notification_type,
          'sourceModule', n.source_module,
          'titleKey', n.title_key,
          'linkHref', n.link_href,
          'priority', n.priority,
          'createdAt', n.created_at
        ) ORDER BY n.created_at DESC, n.id DESC)
        FROM app_internal.read_notifications(p_session_hash, 3, false) n
      ), '[]'::jsonb)
    )
    INTO unread_notifications;
  END IF;

  RETURN jsonb_build_object(
    'preferences', jsonb_build_object(
      'version', pref_version,
      'widgets', widgets_cfg
    ),
    'spaceState', latest_space_state,
    'coupleSummary', couple_summary,
    'upcomingEvents', upcoming_events,
    'recentMemories', recent_memories,
    'goalsProgress', goals_progress,
    'unreadNotifications', unread_notifications
  );
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_home_dashboard(text) FROM PUBLIC;

-- 5. Rate-limit policies for new endpoints + least-privilege runtime grants.
DO $policy$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
  FROM pg_constraint
  WHERE conrelid = 'app_internal.pairing_request_policies'::regclass
    AND conname = 'pairing_request_policies_action_check';
  IF v_def IS NOT NULL AND position('home_dashboard' in v_def) = 0 THEN
    ALTER TABLE app_internal.pairing_request_policies
      DROP CONSTRAINT pairing_request_policies_action_check;
    EXECUTE format(
      'ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action IN (''profile_avatar'',''profile_couple_links'',''home_dashboard'',''home_widgets''))',
      substring(v_def from 'CHECK \((.*)\)')
    );
  END IF;
END;
$policy$;

INSERT INTO app_internal.pairing_request_policies(action, max_requests, window_seconds)
VALUES
  ('profile_avatar', 20, 60),
  ('profile_couple_links', 20, 60),
  ('home_dashboard', 60, 60),
  ('home_widgets', 20, 60)
ON CONFLICT(action) DO NOTHING;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION
      app_internal.read_my_avatar_status(text),
      app_internal.update_my_profile_avatar(text, uuid, bigint, uuid),
      app_internal.read_couple_profile_extended(text, uuid),
      app_internal.update_couple_profile_links(text, uuid, uuid, bigint, uuid, uuid),
      app_internal.update_home_widgets(text, uuid, bigint, jsonb),
      app_internal.read_home_dashboard(text)
    TO ourspace_runtime;
  END IF;
END;
$runtime$;
