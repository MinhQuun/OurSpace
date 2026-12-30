-- Couple Calendar / Events Reads

CREATE FUNCTION app_internal.can_manage_calendar_event(p_session_hash TEXT, p_event UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT FROM couple_calendar.events e WHERE e.id = p_event
        AND app_internal.can_read_resource(p_session_hash, e.id)
        AND app_internal.calendar_space_writable(e.id)
        AND (e.owner_id = app_internal.session_actor(p_session_hash)
        OR EXISTS (
        SELECT FROM account_platform.resource_grants g WHERE g.resource_id = e.id
        AND g.grantee_id = app_internal.session_actor(p_session_hash)
        AND g.role = 'editor' AND g.revoked_at IS NULL))
    )
$$;

CREATE FUNCTION app_internal.list_calendar_event_media(p_session_hash TEXT, p_event_id UUID)
RETURNS TABLE(
    usage_id UUID,
    media_id UUID,
    variant_id UUID,
    title TEXT,
    mime_type TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    can_unlink BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT u.id, u.media_id, u.variant_id, m.title, m.mime_type, u.created_at,
        (r.owner_id = app_internal.session_actor(p_session_hash) OR u.created_by = app_internal.session_actor
        (p_session_hash))
    FROM media_library.media_usage_links u
    JOIN media_library.media m ON m.id = u.media_id
    JOIN account_platform.resources r ON r.id = m.id
    JOIN account_platform.resources event_resource ON event_resource.id = u.consumer_resource_id
    LEFT JOIN media_library.media_variants v ON v.id = u.variant_id
        AND v.media_id = u.media_id
    WHERE u.consumer_module = 'M05' AND u.consumer_resource_id = p_event_id
        AND u.usage_type = 'event' AND u.revoked_at IS NULL
        AND r.module = 'M02' AND r.kind = 'media' AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND event_resource.module = 'M05' AND event_resource.kind = 'event'
        AND event_resource.deleted_at IS NULL
        AND (u.variant_id IS NULL OR v.state = 'ready')
        AND app_internal.can_read_resource(p_session_hash, p_event_id)
        AND app_internal.can_read_resource(p_session_hash, u.media_id)
        AND app_internal.can_read_media_usage_consumer(p_session_hash, 'M05', p_event_id)
    ORDER BY u.created_at, u.id
$$;

CREATE FUNCTION app_internal.list_calendar_event_revisions(p_session_hash TEXT, p_event UUID)
RETURNS TABLE(
    revision BIGINT,
    actor_id UUID,
    action TEXT,
    snapshot JSONB,
    occurred_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF app_internal.session_actor(p_session_hash) IS NULL OR p_event IS NULL
        OR NOT app_internal.can_read_resource(p_session_hash, p_event) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY SELECT h.revision, h.actor_id, h.action, h.snapshot, h.occurred_at
    FROM couple_calendar.event_revisions h
    WHERE h.event_id = p_event
    ORDER BY h.revision DESC;
END;
$$;

CREATE FUNCTION app_internal.list_calendar_events(
    p_session_hash TEXT,
    p_from DATE,
    p_through DATE
)
RETURNS TABLE(
    id UUID,
    title TEXT,
    category TEXT,
    description TEXT,
    status TEXT,
    is_all_day BOOLEAN,
    start_date DATE,
    end_date DATE,
    time_zone TEXT,
    start_local TIMESTAMP WITHOUT TIME ZONE,
    start_at TIMESTAMP WITH TIME ZONE,
    start_offset_minutes SMALLINT,
    end_local TIMESTAMP WITHOUT TIME ZONE,
    end_at TIMESTAMP WITH TIME ZONE,
    end_offset_minutes SMALLINT,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.id, e.title, e.category, e.description, e.status, e.is_all_day, e.start_date, e.end_date,
        e.time_zone, e.start_local, e.start_at, e.start_offset_minutes, e.end_local, e.end_at,
        e.end_offset_minutes, e.created_at, e.updated_at, e.version
    FROM couple_calendar.events e JOIN account_platform.resources r ON r.id = e.id
    WHERE app_internal.can_read_resource(p_session_hash, e.id)
        AND r.module = 'M05' AND r.kind = 'event'
        AND p_from IS NOT NULL AND p_through IS NOT NULL
        AND p_through >= p_from AND p_through <= p_from+366
        AND e.start_date <= p_through
        AND COALESCE(e.end_date, e.end_local::DATE, e.start_date) >= p_from
    ORDER BY e.start_date, e.start_at NULLS FIRST, e.id
$$;

CREATE FUNCTION app_internal.read_calendar_event_detail(p_session_hash TEXT, p_event UUID)
RETURNS TABLE(
    id UUID,
    title TEXT,
    category TEXT,
    description TEXT,
    status TEXT,
    is_all_day BOOLEAN,
    start_date DATE,
    end_date DATE,
    time_zone TEXT,
    start_local TIMESTAMP WITHOUT TIME ZONE,
    start_at TIMESTAMP WITH TIME ZONE,
    start_offset_minutes SMALLINT,
    end_local TIMESTAMP WITHOUT TIME ZONE,
    end_at TIMESTAMP WITH TIME ZONE,
    end_offset_minutes SMALLINT,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT,
    attendees JSONB,
    is_owner BOOLEAN,
    invitation_options JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.id, e.title, e.category, e.description, e.status, e.is_all_day, e.start_date, e.end_date,
        e.time_zone, e.start_local, e.start_at, e.start_offset_minutes, e.end_local, e.end_at,
        e.end_offset_minutes, e.created_at, e.updated_at, e.version,
        (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'participant_id', p.participant_id,
        'display_name', CASE WHEN p.participant_id = app_internal.session_actor(p_session_hash) THEN
        (
        SELECT own_profile.display_name FROM account_platform.profiles own_profile
        JOIN account_platform.accounts own_account ON own_account.id = own_profile.user_id
        AND own_account.state = 'active'
        WHERE own_profile.user_id = p.participant_id
    ) ELSE (
        SELECT app_internal.read_partner_profile(p_session_hash, viewer_membership.space_id)->>
        'display_name'
        FROM account_platform.couple_memberships viewer_membership
        JOIN account_platform.couple_memberships participant_membership
        ON participant_membership.space_id = viewer_membership.space_id
        JOIN account_platform.couple_spaces shared_space
        ON shared_space.id = viewer_membership.space_id AND shared_space.state = 'active'
        WHERE viewer_membership.account_id = app_internal.session_actor(p_session_hash)
        AND participant_membership.account_id = p.participant_id
        LIMIT 1
    ) END,
        'response', COALESCE(a.response, 'no_response'),
        'responded_at', a.responded_at,
        'is_self', p.participant_id = app_internal.session_actor(p_session_hash),
        'is_owner', p.participant_id = e.owner_id
    ) ORDER BY (p.participant_id = e.owner_id) DESC, p.participant_id), '[]'::JSONB)
        FROM (
        SELECT invited.participant_id
        FROM couple_calendar.event_attendance invited
        LEFT JOIN account_platform.resource_grants g ON g.id = invited.grant_id
        LEFT JOIN account_platform.couple_spaces s ON s.id = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE invited.event_id = e.id AND (invited.participant_id = e.owner_id
        OR (
        g.resource_id = e.id AND g.grantee_id = invited.participant_id
        AND g.revoked_at IS NULL
        AND g.role IN ('viewer', 'commenter', 'editor')
        AND (s.state = 'active' OR (s.state IN ('disconnecting', 'frozen')
        AND d.processing_until > statement_timestamp()))))
    ) p
        LEFT JOIN couple_calendar.event_attendance a
        ON a.event_id = e.id AND a.participant_id = p.participant_id
    ) AS attendees,
        e.owner_id = app_internal.session_actor(p_session_hash) AS is_owner,
        CASE WHEN e.owner_id = app_internal.session_actor(p_session_hash) THEN (
        SELECT COALESCE(jsonb_agg(jsonb_build_object('participant_id', candidate.id,
        'is_self', candidate.id = e.owner_id) ORDER BY candidate.id), '[]'::JSONB)
        FROM (
        SELECT e.owner_id AS id
        UNION
        SELECT g.grantee_id FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = e.id AND g.revoked_at IS NULL AND s.state = 'active'
        AND g.role IN ('viewer', 'commenter', 'editor')
    ) candidate
    ) ELSE '[]'::JSONB END AS invitation_options
    FROM couple_calendar.events e JOIN account_platform.resources r ON r.id = e.id
    WHERE e.id = p_event AND r.module = 'M05' AND r.kind = 'event'
        AND app_internal.can_read_resource(p_session_hash, e.id)
$$;

CREATE FUNCTION app_internal.read_calendar_preferences(p_hash TEXT)
RETURNS TABLE(
    week_start TEXT,
    default_view TEXT,
    show_personal BOOLEAN,
    show_shared BOOLEAN,
    show_counter BOOLEAN,
    default_reminder_offsets INTEGER[],
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(s.week_start, 'monday'), COALESCE(s.default_view, 'month'),
        COALESCE(s.show_personal, TRUE), COALESCE(s.show_shared, TRUE), COALESCE(s.show_counter,
        TRUE),
        COALESCE(s.default_reminder_offsets, '{}'::INTEGER[]), COALESCE(s.version, 0)
    FROM account_platform.accounts a
    LEFT JOIN couple_calendar.personal_settings s ON s.account_id = a.id
    WHERE a.id = app_internal.session_actor(p_hash) AND a.state = 'active'
        AND EXISTS (SELECT FROM account_platform.sessions x WHERE x.account_id = a.id
        AND x.token_hash = p_hash AND x.revoked_at IS NULL AND x.expires_at > clock_timestamp())
$$;
