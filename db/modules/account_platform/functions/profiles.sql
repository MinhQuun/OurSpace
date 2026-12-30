-- Account Platform / Profiles

CREATE FUNCTION app_internal.can_read_couple_profile(p_session_hash TEXT, p_space UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (SELECT 1 FROM account_platform.couple_spaces s
        JOIN account_platform.couple_memberships m ON m.space_id = s.id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE s.id = p_space AND m.account_id = app_internal.session_actor(p_session_hash)
        AND (s.state = 'active' OR (s.state IN ('disconnecting', 'frozen')
        AND d.processing_until > statement_timestamp())));
$$;

CREATE FUNCTION app_internal.guard_couple_profile()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'retain profile history' USING ERRCODE = '23514';
    END IF;
    IF TG_OP = 'UPDATE' THEN
        IF NEW.space_id <> OLD.space_id THEN
            RAISE EXCEPTION 'immutable Space' USING ERRCODE = '23514';
        END IF;
        NEW.version := OLD.version+1;
    ELSE
        NEW.version := 1;
    END IF;
    NEW.updated_at := clock_timestamp();
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.guard_couple_profile_revision()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    RAISE EXCEPTION 'immutable profile revision' USING ERRCODE = '23514';
END;
$$;

CREATE FUNCTION app_internal.guard_personal_preferences()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.user_id <> OLD.user_id THEN
        RAISE EXCEPTION 'immutable preference owner' USING ERRCODE = '23514';
    END IF;
    -- Reject arbitrary offsets/abbreviations; use named database timezone identifiers.
    IF NEW.timezone IS NULL OR NOT EXISTS (SELECT 1 FROM pg_timezone_names
        WHERE name = NEW.timezone
        AND (name = 'UTC' OR name LIKE '%/%') AND name NOT LIKE 'posix/%'
        AND name NOT LIKE 'right/%') THEN
        RAISE EXCEPTION 'invalid timezone' USING ERRCODE = '22023';
    END IF;
    NEW.version := CASE WHEN TG_OP = 'INSERT' THEN 1 ELSE OLD.version+1 END;
    NEW.modified_at := clock_timestamp();
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.guard_profile_field_grant()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'retain grant history' USING ERRCODE = '23514';
    END IF;
    IF (NEW.id, NEW.profile_id, NEW.field, NEW.grantee_id, NEW.space_id, NEW.granted_at)
    IS DISTINCT FROM (OLD.id, OLD.profile_id, OLD.field, OLD.grantee_id, OLD.space_id, OLD.granted_at)
        OR OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL THEN
        RAISE EXCEPTION 'immutable profile grant binding' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.guard_profile_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NEW.user_id <> OLD.user_id THEN
        RAISE EXCEPTION 'immutable profile identity' USING ERRCODE = '42501';
    END IF;
    NEW.version := OLD.version+1;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.issue_profile_field_grant(
    p_session_hash TEXT,
    p_command UUID,
    p_profile UUID,
    p_space UUID,
    p_recipient UUID,
    p_field TEXT,
    p_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    profile account_platform.profiles%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    grant_id UUID;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_profile IS NULL OR p_space IS NULL OR p_recipient IS NULL
        OR p_field IS NULL OR p_field NOT IN ('display_name', 'avatar_ref', 'nickname', 'birthday',
        'bio') OR p_version IS NULL
        OR p_version < 1 OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'explicit grant required' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_active_space_write(p_session_hash, p_space);
    IF actor = p_recipient OR NOT EXISTS (SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.accounts a ON a.id = m.account_id WHERE m.space_id = p_space
        AND m.account_id = p_recipient AND a.state = 'active') THEN
        RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO profile FROM account_platform.profiles WHERE user_id = p_profile
        AND user_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(p_profile::TEXT || ':' || p_space::TEXT || ':' ||
        p_recipient::TEXT || ':' || p_field || ':' || p_version::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'profile.field.grant'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF profile.version <> p_version THEN
        RAISE EXCEPTION 'permission conflict' USING ERRCODE = '23505';
    END IF;
    grant_id := gen_random_uuid();
    INSERT INTO account_platform.profile_field_grants(id, profile_id, field, grantee_id, space_id)
    VALUES (grant_id, p_profile, p_field, p_recipient, p_space);
    UPDATE account_platform.profiles SET version = version+1 WHERE user_id = p_profile
        RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'profile.field.grant', fingerprint, grant_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'profile.field.grant', p_profile);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_profile, revision, 'profile.field.granted');
    RETURN grant_id;
END;
$$;

CREATE FUNCTION app_internal.list_my_profile_field_grants(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    field TEXT,
    grantee_id UUID,
    space_id UUID,
    granted_at TIMESTAMP WITH TIME ZONE,
    revoked_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT g.id, g.field, g.grantee_id, g.space_id, g.granted_at, g.revoked_at
    FROM account_platform.profile_field_grants g WHERE g.profile_id = app_internal.session_actor(
        p_session_hash)
    ORDER BY g.granted_at, g.id;
$$;

CREATE FUNCTION app_internal.read_home_dashboard(p_session_hash TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    pref_row account_platform.home_widget_preferences%ROWTYPE;
    widgets_cfg JSONB;
    pref_version BIGINT;
    default_widgets CONSTANT JSONB :=
        '[
    {"id":"couple_summary","enabled":true},
    {"id":"upcoming_events","enabled":true},
    {"id":"recent_memories","enabled":true},
    {"id":"goals_progress","enabled":true},
    {"id":"unread_notifications","enabled":true}
  ]'::JSONB;
    latest_space_id UUID;
    latest_space_state TEXT;
    couple_summary JSONB := NULL;
    upcoming_events JSONB := NULL;
    recent_memories JSONB := NULL;
    goals_progress JSONB := NULL;
    unread_notifications JSONB := NULL;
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
    JOIN account_platform.couple_memberships m ON m.space_id = s.id
        AND m.account_id = actor
    LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
    WHERE s.state = 'active'
        OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > statement_timestamp())
    ORDER BY (s.state = 'active') DESC, s.created_at DESC, s.id DESC
    LIMIT 1;

    -- Widget 1: couple_summary (live read of Space + M02 cover + M05 anniversary)
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(widgets_cfg) w
        WHERE w->>'id' = 'couple_summary' AND (w->>'enabled')::BOOLEAN = TRUE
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
        WHERE w->>'id' = 'upcoming_events' AND (w->>'enabled')::BOOLEAN = TRUE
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
            AND COALESCE(e.end_date, e.start_date) >= (clock_timestamp() AT TIME ZONE 'UTC')::DATE -
            1
            AND app_internal.can_read_resource(p_session_hash, e.id)
        ),
            top_rows AS (
            SELECT id, title, category, status, is_all_day, start_date, end_date, start_at,
            time_zone, sort_date
            FROM visible
            ORDER BY sort_date ASC, id ASC
            LIMIT 5
        )
        SELECT jsonb_build_object(
            'totalCount', (SELECT count(*)::INTEGER FROM visible),
            'items', COALESCE((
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
        ), '[]'::JSONB)
        )
        INTO upcoming_events;
    END IF;

    -- Widget 3: recent_memories (M01 photobooks + diary + M08 published/draft moments; NO sealed/secret)
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(widgets_cfg) w
        WHERE w->>'id' = 'recent_memories' AND (w->>'enabled')::BOOLEAN = TRUE
    ) THEN
        WITH visible AS (
            SELECT
            pb.id,
            'photobook'::TEXT AS kind,
            'M01'::TEXT AS module,
            CASE WHEN owner_or_editor.allowed THEN pb.title ELSE publication.title END AS title,
            CASE WHEN owner_or_editor.allowed THEN pb.status ELSE 'published'::TEXT END AS status,
            CASE WHEN owner_or_editor.allowed THEN pb.updated_at ELSE publication.published_at END
            AS updated_at,
            '/photobooks'::TEXT AS href
            FROM photobooks.photobooks pb
            JOIN account_platform.resources r ON r.id = pb.id
            LEFT JOIN LATERAL (
            SELECT TRUE AS allowed
            WHERE r.owner_id = actor
            OR EXISTS (
            SELECT 1
            FROM account_platform.resource_grants g
            WHERE g.resource_id = pb.id
            AND g.grantee_id = actor
            AND g.role = 'editor'
            AND g.revoked_at IS NULL
        )
        ) owner_or_editor ON TRUE
            LEFT JOIN photobooks.photobook_publications publication
            ON publication.id = pb.published_publication_id
            AND publication.book_id = pb.id
            WHERE r.module = 'M01'
            AND r.kind = 'photobook'
            AND r.deleted_at IS NULL
            AND r.access_mode = 'standard'
            AND app_internal.can_read_resource(p_session_hash, pb.id)
            AND (
            (COALESCE(owner_or_editor.allowed, FALSE) AND pb.status NOT IN ('archived', 'trashed'))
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
            de.id, 'diary'::TEXT AS kind, 'M01'::TEXT AS module,
            COALESCE(NULLIF(btrim(de.title), ''), 'Nhật ký') AS title, de.status, de.updated_at,
            '/diary'::TEXT AS href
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
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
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
            sm.id, 'moment'::TEXT AS kind, 'M08'::TEXT AS module,
            sm.title, sm.state AS status, sm.updated_at, '/special-moments'::TEXT AS href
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
            'totalCount', (SELECT count(*)::INTEGER FROM visible),
            'items', COALESCE((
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
        ), '[]'::JSONB)
        )
        INTO recent_memories;
    END IF;

    -- Widget 4: goals_progress (M06 goals; linked M03 visits computed live & ACL-filtered)
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(widgets_cfg) w
        WHERE w->>'id' = 'goals_progress' AND (w->>'enabled')::BOOLEAN = TRUE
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
            'activeCount', (SELECT count(*)::INTEGER FROM visible WHERE state IN ('active', 'draft',
            'paused')),
            'completedCount', (SELECT count(*)::INTEGER FROM visible
            WHERE state = 'completed'),
            'items', COALESCE((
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
            WHEN t.method = 'linked' THEN COALESCE((lp.progress->>'unavailable')::BOOLEAN, FALSE)
            ELSE FALSE
            END,
            'target', t.target,
            'unit', t.unit,
            'outcomeMet', CASE WHEN t.method = 'outcome' THEN to_jsonb(t.outcome_met)
            ELSE NULL END,
            'deadlineDate', t.deadline_date
        ) ORDER BY t.updated_at DESC, t.id ASC)
            FROM top_rows t
            LEFT JOIN LATERAL (
            SELECT CASE WHEN t.method = 'linked' THEN bucket_list.linked_progress(p_session_hash, t.g)
            END AS progress
        ) lp ON TRUE
        ), '[]'::JSONB)
        )
        INTO goals_progress;
    END IF;

    -- Widget 5: unread_notifications (delegates to ACL-filtered M10 notification readers)
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(widgets_cfg) w
        WHERE w->>'id' = 'unread_notifications' AND (w->>'enabled')::BOOLEAN = TRUE
    ) THEN
        SELECT jsonb_build_object(
            'unreadCount', app_internal.unread_notification_count(p_session_hash),
            'items', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', n.id,
            'notificationType', n.notification_type,
            'sourceModule', n.source_module,
            'titleKey', n.title_key,
            'linkHref', n.link_href,
            'priority', n.priority,
            'createdAt', n.created_at
        ) ORDER BY n.created_at DESC, n.id DESC)
            FROM app_internal.read_notifications(p_session_hash, 3, FALSE) n
        ), '[]'::JSONB)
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
$$;

CREATE FUNCTION app_internal.read_my_avatar_status(p_session_hash TEXT)
RETURNS TABLE(has_avatar_ref BOOLEAN, avatar_ref UUID, avatar_accessible BOOLEAN)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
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
    WHEN p.avatar_ref IS NULL THEN FALSE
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
$$;

CREATE FUNCTION app_internal.read_my_profile(p_session_hash TEXT)
RETURNS TABLE(
    user_id UUID,
    display_name TEXT,
    nickname TEXT,
    birthday DATE,
    bio TEXT,
    avatar_ref UUID,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT p.user_id, p.display_name, p.nickname, p.birthday, p.bio,
        CASE WHEN app_internal.can_read_resource(p_session_hash, p.avatar_ref) THEN p.avatar_ref END,
        p.version
    FROM account_platform.profiles p WHERE p.user_id = app_internal.session_actor(p_session_hash);
$$;

CREATE FUNCTION app_internal.read_partner_profile(p_session_hash TEXT, p_space UUID)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_object_agg(g.field, CASE g.field
        WHEN 'display_name' THEN to_jsonb(p.display_name)
        WHEN 'nickname' THEN to_jsonb(p.nickname)
        WHEN 'birthday' THEN to_jsonb(to_char(p.birthday, 'YYYY-MM-DD'))
        WHEN 'bio' THEN to_jsonb(p.bio)
        WHEN 'avatar_ref' THEN to_jsonb(p.avatar_ref)
        END), '{}'::JSONB)
    FROM account_platform.profile_field_grants g
    JOIN account_platform.profiles p ON p.user_id = g.profile_id
    JOIN account_platform.accounts owner ON owner.id = p.user_id AND owner.state = 'active'
    JOIN account_platform.couple_spaces s ON s.id = g.space_id
    LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
    WHERE g.space_id = p_space AND g.grantee_id = app_internal.session_actor(p_session_hash)
        AND g.revoked_at IS NULL
        AND (s.state = 'active' OR (s.state IN ('disconnecting', 'frozen')
        AND d.processing_until > statement_timestamp()))
        AND (g.field <> 'avatar_ref' OR (p.avatar_ref IS NOT NULL
        AND app_internal.can_read_resource(p_session_hash, p.avatar_ref)));
$$;

CREATE FUNCTION app_internal.read_personal_preferences(p_session_hash TEXT)
RETURNS TABLE(
    theme TEXT,
    LANGUAGE TEXT,
    timezone TEXT,
    date_format TEXT,
    hour_cycle TEXT,
    reduced_motion TEXT,
    font_scale NUMERIC,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(p.theme, 'system'), COALESCE(p.language, 'vi-VN'), COALESCE(p.timezone,
        'Asia/Ho_Chi_Minh'),
        COALESCE(p.date_format, 'dd/MM/yyyy'), COALESCE(p.hour_cycle, 'h23'), COALESCE(p.reduced_motion,
        'system'),
        COALESCE(p.font_scale, 1), COALESCE(p.version, 0)
    FROM account_platform.accounts a LEFT JOIN account_platform.personal_preferences p ON p.user_id
        = a.id
    WHERE a.id = app_internal.session_actor(p_session_hash);
$$;

CREATE FUNCTION app_internal.record_couple_profile_revision()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    INSERT INTO account_platform.couple_profile_revisions(
        space_id, version, title, accent, cover_media_ref, anniversary_id, actor_id, recorded_at
    )
    VALUES (
        NEW.space_id, NEW.version, NEW.title, NEW.accent, NEW.cover_media_ref, NEW.anniversary_id,
        NEW.updated_by, NEW.updated_at
    );
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.revoke_profile_field_grant(
    p_session_hash TEXT,
    p_command UUID,
    p_profile UUID,
    p_grant UUID,
    p_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    profile account_platform.profiles%ROWTYPE;
    grant_row account_platform.profile_field_grants%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_profile IS NULL OR p_grant IS NULL OR p_version IS NULL
        OR p_version < 1 OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'explicit revocation required' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO profile FROM account_platform.profiles WHERE user_id = p_profile
        AND user_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(p_profile::TEXT || ':' || p_grant::TEXT || ':' ||
        p_version::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'profile.field.revoke'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO grant_row FROM account_platform.profile_field_grants
        WHERE id = p_grant AND profile_id = p_profile FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF profile.version <> p_version OR grant_row.revoked_at IS NOT NULL THEN
        RAISE EXCEPTION 'permission conflict' USING ERRCODE = '23505';
    END IF;
    UPDATE account_platform.profile_field_grants SET revoked_at = clock_timestamp()
        WHERE id = p_grant;
    UPDATE account_platform.profiles SET version = version+1 WHERE user_id = p_profile
        RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'profile.field.revoke', fingerprint, p_grant);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'profile.field.revoke', p_profile);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_profile, revision, 'profile.field.revoked');
    RETURN p_grant;
END;
$$;

CREATE FUNCTION app_internal.update_couple_profile(
    p_session_hash TEXT,
    p_command UUID,
    p_space UUID,
    p_version BIGINT,
    p_title TEXT,
    p_accent TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    current_version BIGINT;
    revision BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    p_title := btrim(p_title);
    p_accent := lower(btrim(p_accent));
    IF p_command IS NULL OR p_space IS NULL OR p_version IS NULL OR p_version < 0
        OR (p_title IS NOT NULL AND (length(p_title) NOT BETWEEN 1
        AND 120 OR p_title ~ '^[[:space:]]*$'))
        OR (p_accent IS NOT NULL AND p_accent !~ '^#[0-9a-f]{6}$') THEN
        RAISE EXCEPTION 'invalid profile' USING ERRCODE = '22023';
    END IF;
    -- Serializes initial creation as well as updates; version zero means absent profile.
    -- Acquire before lifecycle locks so waiting commands revalidate live authorization.
    PERFORM pg_advisory_xact_lock(hashtextextended('couple-profile:' || p_space::TEXT, 0));
    actor := app_internal.lock_active_space_write(p_session_hash, p_space);
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_space, p_version, p_title, p_accent)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'couple.profile.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT version INTO current_version FROM account_platform.couple_profiles
        WHERE space_id = p_space FOR UPDATE;
    IF COALESCE(current_version, 0) <> p_version THEN
        RAISE EXCEPTION 'profile conflict' USING ERRCODE = '23505';
    END IF;
    IF current_version IS NULL THEN
        INSERT INTO account_platform.couple_profiles(space_id, title, accent, updated_by)
            VALUES (p_space, p_title, p_accent, actor)
        RETURNING version INTO revision;
    ELSE
        UPDATE account_platform.couple_profiles SET title = p_title, accent = p_accent, updated_by =
            actor WHERE space_id = p_space
        RETURNING version INTO revision;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'couple.profile.update', fingerprint, p_space);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'couple.profile.update', p_space);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_space, revision, 'couple.profile.updated');
    RETURN p_space;
END;
$_$;

CREATE FUNCTION app_internal.update_couple_profile_links(
    p_session_hash TEXT,
    p_command UUID,
    p_space UUID,
    p_version BIGINT,
    p_cover_media_ref UUID,
    p_anniversary_id UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_version BIGINT;
    revision BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    IF p_command IS NULL OR p_space IS NULL OR p_version IS NULL OR p_version < 0 THEN
        RAISE EXCEPTION 'invalid profile' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('couple-profile:' || p_space::TEXT, 0));
    actor := app_internal.lock_active_space_write(p_session_hash, p_space);
    fingerprint := encode(
        sha256(
        convert_to(
        jsonb_build_array(p_space, p_version, p_cover_media_ref, p_anniversary_id)::TEXT,
        'UTF8'
    )
    ),
        'hex'
    );
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'couple.profile.links.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT version INTO current_version
    FROM account_platform.couple_profiles
    WHERE space_id = p_space
    FOR UPDATE;
    IF COALESCE(current_version, 0) <> p_version THEN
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
        INSERT INTO account_platform.couple_profiles(space_id, cover_media_ref, anniversary_id,
            updated_by)
        VALUES (p_space, p_cover_media_ref, p_anniversary_id, actor)
        RETURNING version INTO revision;
    ELSE
        UPDATE account_platform.couple_profiles
        SET cover_media_ref = p_cover_media_ref,
            anniversary_id = p_anniversary_id,
            updated_by = actor
        WHERE space_id = p_space
        RETURNING version INTO revision;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'couple.profile.links.update', fingerprint, p_space);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'couple.profile.links.update', p_space);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_space, revision,
        'couple.profile.links.updated');
    RETURN p_space;
END;
$$;

CREATE FUNCTION app_internal.update_home_widgets(
    p_session_hash TEXT,
    p_command UUID,
    p_version BIGINT,
    p_widgets JSONB
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_version BIGINT;
    new_version BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    IF p_command IS NULL OR p_version IS NULL OR p_version < 0 OR NOT app_internal.valid_home_widgets
        (p_widgets) THEN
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
        sha256(convert_to(jsonb_build_array(p_version, p_widgets)::TEXT, 'UTF8')),
        'hex'
    );
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'home.widgets.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        SELECT version INTO new_version FROM account_platform.home_widget_preferences
            WHERE user_id = actor;
        RETURN COALESCE(new_version, 1);
    END IF;
    SELECT version INTO current_version
    FROM account_platform.home_widget_preferences
    WHERE user_id = actor
    FOR UPDATE;
    IF COALESCE(current_version, 0) <> p_version THEN
        RAISE EXCEPTION 'home widgets conflict' USING ERRCODE = '23505';
    END IF;
    IF current_version IS NULL THEN
        INSERT INTO account_platform.home_widget_preferences(user_id, widgets, version, updated_at)
        VALUES (actor, p_widgets, 1, clock_timestamp())
        RETURNING version INTO new_version;
    ELSE
        UPDATE account_platform.home_widget_preferences
        SET widgets = p_widgets,
            version = version + 1,
            updated_at = clock_timestamp()
        WHERE user_id = actor
        RETURNING version INTO new_version;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'home.widgets.update', fingerprint, actor);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'home.widgets.update', actor);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', actor, new_version, 'home.widgets.updated');
    RETURN new_version;
END;
$$;

CREATE FUNCTION app_internal.update_my_profile(
    p_session_hash TEXT,
    p_command UUID,
    p_version BIGINT,
    p_display_name TEXT,
    p_nickname TEXT,
    p_birthday DATE,
    p_bio TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    current_profile account_platform.profiles%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    p_display_name := btrim(p_display_name);
    p_nickname := NULLIF(btrim(p_nickname), '');
    p_bio := NULLIF(p_bio, '');
    IF p_command IS NULL OR p_version IS NULL OR p_version < 1 OR p_display_name IS NULL
        OR length(p_display_name) NOT BETWEEN 1 AND 120 OR p_display_name ~ '^[[:space:]]*$'
        OR length(p_nickname) > 120 OR length(p_bio) > 4000
        OR (p_birthday IS NOT NULL AND NOT isfinite(p_birthday)) THEN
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
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO current_profile FROM account_platform.profiles WHERE user_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_version, p_display_name, p_nickname,
        p_birthday-DATE '2000-01-01', p_bio)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'profile.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF current_profile.version <> p_version THEN
        RAISE EXCEPTION 'profile conflict' USING ERRCODE = '23505';
    END IF;
    UPDATE account_platform.profiles SET display_name = p_display_name, nickname = p_nickname,
        birthday = p_birthday, bio = p_bio
    WHERE user_id = actor RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'profile.update', fingerprint, actor);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'profile.update', actor);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', actor, revision, 'profile.updated');
    RETURN actor;
END;
$_$;

CREATE FUNCTION app_internal.update_my_profile(
    p_session_hash TEXT,
    p_command UUID,
    p_version BIGINT,
    p_display_name TEXT,
    p_nickname TEXT,
    p_birthday DATE,
    p_bio TEXT,
    p_avatar_ref UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    current_profile account_platform.profiles%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    p_display_name := btrim(p_display_name);
    p_nickname := NULLIF(btrim(p_nickname), '');
    p_bio := NULLIF(p_bio, '');
    IF p_command IS NULL OR p_version IS NULL OR p_version < 1 OR p_display_name IS NULL
        OR length(p_display_name) NOT BETWEEN 1 AND 120 OR p_display_name ~ '^[[:space:]]*$'
        OR length(p_nickname) > 120 OR length(p_bio) > 4000
        OR (p_birthday IS NOT NULL AND NOT isfinite(p_birthday)) THEN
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
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO current_profile FROM account_platform.profiles WHERE user_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_version, p_display_name, p_nickname,
        p_birthday-DATE '2000-01-01', p_bio, p_avatar_ref)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'profile.avatar.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF current_profile.version <> p_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
    END IF;
    IF p_avatar_ref IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resources WHERE id = p_avatar_ref
            AND module = 'M02' FOR SHARE;
        IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash, p_avatar_ref) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    UPDATE account_platform.profiles SET display_name = p_display_name, nickname = p_nickname,
        birthday = p_birthday,
        bio = p_bio, avatar_ref = p_avatar_ref WHERE user_id = actor
        RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'profile.avatar.update', fingerprint, actor);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'profile.avatar.update', actor);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', actor, revision, 'profile.updated');
    RETURN actor;
END;
$_$;

CREATE FUNCTION app_internal.update_my_profile_avatar(
    p_session_hash TEXT,
    p_command UUID,
    p_version BIGINT,
    p_avatar_ref UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_profile account_platform.profiles%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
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
        sha256(convert_to(jsonb_build_array(p_version, p_avatar_ref)::TEXT, 'UTF8')),
        'hex'
    );
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'profile.avatar.only.update'
            OR prior.request_hash <> fingerprint THEN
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
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'profile.avatar.only.update', fingerprint, actor);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'profile.avatar.only.update', actor);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', actor, revision, 'profile.avatar.updated');
    RETURN actor;
END;
$$;

CREATE FUNCTION app_internal.update_personal_preferences(
    p_session_hash TEXT,
    p_command UUID,
    p_version BIGINT,
    p_theme TEXT,
    p_language TEXT,
    p_timezone TEXT,
    p_date_format TEXT,
    p_hour_cycle TEXT,
    p_reduced_motion TEXT,
    p_font_scale NUMERIC
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_version BIGINT;
    revision BIGINT;
    fingerprint TEXT;
    prior app_internal.command_receipts%ROWTYPE;
BEGIN
    IF p_command IS NULL OR p_version IS NULL OR p_version < 0
        OR p_theme IS NULL OR p_theme NOT IN ('light', 'dark', 'system')
        OR p_language IS DISTINCT FROM 'vi-VN'
        OR p_date_format IS NULL OR p_date_format NOT IN ('dd/MM/yyyy', 'MM/dd/yyyy', 'yyyy-MM-dd')
        OR p_hour_cycle IS NULL OR p_hour_cycle NOT IN ('h12', 'h23')
        OR p_reduced_motion IS NULL OR p_reduced_motion NOT IN ('system', 'reduce')
        OR p_font_scale IS NULL OR p_font_scale NOT BETWEEN 1 AND 2
        OR p_font_scale <> round(p_font_scale, 2)
        OR p_timezone IS NULL OR NOT EXISTS (SELECT 1 FROM pg_timezone_names
        WHERE name = p_timezone
        AND (name = 'UTC' OR name LIKE '%/%') AND name NOT LIKE 'posix/%'
        AND name NOT LIKE 'right/%') THEN
        RAISE EXCEPTION 'invalid preferences' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_version, p_theme, p_language,
        p_timezone,
        p_date_format, p_hour_cycle, p_reduced_motion, trim_scale(p_font_scale))::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'preferences.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT version INTO current_version FROM account_platform.personal_preferences
        WHERE user_id = actor FOR UPDATE;
    IF COALESCE(current_version, 0) <> p_version THEN
        RAISE EXCEPTION 'preference conflict' USING ERRCODE = '23505';
    END IF;
    INSERT INTO account_platform.personal_preferences(user_id, theme, LANGUAGE, timezone,
        date_format, hour_cycle, reduced_motion, font_scale)
    VALUES (actor, p_theme, p_language, p_timezone, p_date_format, p_hour_cycle, p_reduced_motion,
        p_font_scale)
    ON CONFLICT(user_id) DO UPDATE SET theme = EXCLUDED.theme, LANGUAGE = EXCLUDED.language,
        timezone = EXCLUDED.timezone,
        date_format = EXCLUDED.date_format, hour_cycle = EXCLUDED.hour_cycle, reduced_motion =
        EXCLUDED.reduced_motion, font_scale = EXCLUDED.font_scale
    RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'preferences.update', fingerprint, actor);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'preferences.update', actor);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', actor, revision, 'preferences.updated');
    RETURN actor;
END;
$$;

CREATE FUNCTION app_internal.read_couple_profile(p_session_hash TEXT, p_space UUID)
RETURNS TABLE(
    space_id UUID,
    title TEXT,
    accent TEXT,
    version BIGINT,
    updated_by UUID,
    updated_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.id, p.title, p.accent, COALESCE(p.version, 0), p.updated_by, p.updated_at
    FROM account_platform.couple_spaces s LEFT JOIN account_platform.couple_profiles p ON p.space_id
        = s.id
    WHERE s.id = p_space AND app_internal.can_read_couple_profile(p_session_hash, s.id);
$$;

CREATE FUNCTION app_internal.read_couple_profile_extended(p_session_hash TEXT, p_space UUID)
RETURNS TABLE(
    space_id UUID,
    title TEXT,
    accent TEXT,
    version BIGINT,
    updated_by UUID,
    updated_at TIMESTAMP WITH TIME ZONE,
    has_cover_media BOOLEAN,
    cover_media_ref UUID,
    cover_media_accessible BOOLEAN,
    has_anniversary_link BOOLEAN,
    anniversary_id UUID,
    anniversary_accessible BOOLEAN,
    anniversary_name TEXT,
    anniversary_date TEXT,
    anniversary_timezone TEXT,
    anniversary_feb_29_policy TEXT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH base AS (
        SELECT
        s.id AS space_id,
        p.title,
        p.accent,
        COALESCE(p.version, 0) AS version,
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
        COALESCE(b.cover_ok, FALSE) AS cover_media_accessible,
        b.anniversary_id IS NOT NULL AS has_anniversary_link,
        CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN a.id ELSE NULL END AS anniversary_id,
        COALESCE(b.anniv_ok AND a.id IS NOT NULL, FALSE) AS anniversary_accessible,
        CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN a.name ELSE NULL END AS anniversary_name,
        CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN to_char(a.original_date, 'YYYY-MM-DD')
        ELSE NULL END AS anniversary_date,
        CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN a.reference_timezone
        ELSE NULL END AS anniversary_timezone,
        CASE WHEN b.anniv_ok AND a.id IS NOT NULL THEN a.feb_29_policy
        ELSE NULL END AS anniversary_feb_29_policy
    FROM base b
    LEFT JOIN couple_calendar.anniversaries a ON b.anniv_ok AND a.id = b.anniversary_id;
$$;

CREATE FUNCTION app_internal.read_couple_profile_history(
    p_session_hash TEXT,
    p_space UUID,
    p_before BIGINT
)
RETURNS TABLE(
    version BIGINT,
    title TEXT,
    accent TEXT,
    actor_id UUID,
    recorded_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT r.version, r.title, r.accent, r.actor_id, r.recorded_at
        FROM account_platform.couple_profile_revisions r
    WHERE r.space_id = p_space AND (p_before IS NULL OR r.version < p_before)
        AND app_internal.can_read_couple_profile(p_session_hash, p_space)
    ORDER BY r.version DESC LIMIT 50;
$$;
