-- Couple Calendar / Availability

CREATE FUNCTION app_internal.calendar_busy_overlap(
    p_hash TEXT,
    p_start TIMESTAMP WITH TIME ZONE,
    p_end TIMESTAMP WITH TIME ZONE
)
RETURNS TABLE(starts_at TIMESTAMP WITH TIME ZONE, ends_at TIMESTAMP WITH TIME ZONE)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH merged AS (
        SELECT range_agg(tstzrange(GREATEST(b.starts_at, p_start), LEAST(b.ends_at, p_end), '[)'))
        AS windows
        FROM couple_calendar.busy_windows b
        JOIN account_platform.couple_spaces s ON s.id = b.space_id
        AND s.state = 'active' AND s.version = b.space_version
        JOIN account_platform.couple_memberships m ON m.space_id = s.id
        AND m.account_id = app_internal.session_actor(p_hash)
        JOIN couple_calendar.events e ON e.id = b.event_id AND e.owner_id <> m.account_id
        AND e.version = b.event_version
        JOIN account_platform.resources r ON r.id = e.id AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        LEFT JOIN couple_calendar.event_series series ON series.event_id = e.id
        WHERE e.status IN ('tentative', 'confirmed') AND series.version IS NOT DISTINCT
        FROM b.series_version
        AND p_start < p_end AND b.starts_at < p_end AND b.ends_at > p_start
        AND NOT app_internal.can_read_resource(p_hash, b.event_id)
    )
    SELECT lower(span), upper(span) FROM merged CROSS JOIN LATERAL unnest(windows) span
$$;

CREATE FUNCTION app_internal.calendar_busy_window(
    p_hash TEXT,
    p_event UUID,
    p_day DATE,
    p_version BIGINT,
    p_series_version BIGINT,
    p_start TIMESTAMP WITH TIME ZONE,
    p_end TIMESTAMP WITH TIME ZONE,
    p_enabled BOOLEAN,
    p_command UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    e couple_calendar.events%ROWTYPE;
    relation account_platform.couple_spaces%ROWTYPE;
    current_series BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event
        AND owner_id = actor FOR UPDATE;
    IF NOT FOUND OR e.is_all_day OR e.status NOT IN ('tentative', 'confirmed')
        OR NOT app_internal.can_read_resource(p_hash, p_event) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    SELECT version INTO current_series FROM couple_calendar.event_series
        WHERE event_id = p_event FOR SHARE;
    IF current_series IS DISTINCT FROM p_series_version OR e.version IS DISTINCT
        FROM p_version THEN
        RAISE EXCEPTION 'calendar changed' USING ERRCODE = '40001';
    END IF;
    IF p_day IS NULL OR p_start IS NULL OR p_end IS NULL OR p_start >= p_end
        OR (current_series IS NULL AND (p_day <> e.start_date OR e.start_at IS DISTINCT
        FROM p_start
        OR e.end_at IS DISTINCT FROM p_end)) THEN
        RAISE EXCEPTION 'invalid busy interval' USING ERRCODE = '22023';
    END IF;
    SELECT s.* INTO relation FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships m ON m.space_id = s.id
    WHERE m.account_id = actor AND s.state = 'active' FOR SHARE OF s;
    IF p_enabled IS NOT NULL THEN
        IF p_command IS NULL OR (p_enabled AND relation.id IS NULL) THEN
            RAISE EXCEPTION 'no active partner' USING ERRCODE = '42501';
        END IF;
        PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
        fingerprint := encode(sha256(convert_to(jsonb_build_array(p_event, p_day, p_enabled,
            relation.id, p_version, p_series_version)::TEXT, 'UTF8')), 'hex');
        SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
            AND command_id = p_command;
        IF FOUND THEN
            IF prior.module <> 'M05' OR prior.action <> 'calendar.busy.set'
                OR prior.request_hash <> fingerprint THEN
                RAISE EXCEPTION 'busy command conflict' USING ERRCODE = '40001';
            END IF;
        ELSE
            DELETE FROM couple_calendar.busy_windows WHERE event_id = p_event
                AND original_day = p_day;
            IF p_enabled THEN
                INSERT INTO couple_calendar.busy_windows(event_id, original_day, space_id,
                    space_version, event_version, series_version, starts_at, ends_at)
                VALUES (p_event, p_day, relation.id, relation.version, p_version, current_series,
                    p_start, p_end);
            END IF;
            INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action,
                request_hash, result_ref)
            VALUES (actor, p_command, 'M05', 'calendar.busy.set', fingerprint, p_event);
            INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
                resource_id)
            VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.busy.set', p_event);
        END IF;
    END IF;
    RETURN EXISTS (SELECT FROM couple_calendar.busy_windows b WHERE b.event_id = p_event
        AND b.original_day = p_day
        AND b.space_id = relation.id AND b.space_version = relation.version
        AND b.event_version = e.version
        AND b.series_version IS NOT DISTINCT FROM current_series AND b.starts_at = p_start
        AND b.ends_at = p_end);
END;
$$;

CREATE FUNCTION app_internal.calendar_space_writable(p_resource UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT NOT EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p_resource AND g.revoked_at IS NULL AND s.state <> 'active'
    )
$$;

CREATE FUNCTION app_internal.calendar_wall_instant(
    wall TIMESTAMP WITHOUT TIME ZONE,
    ZONE TEXT,
    rule JSONB,
    preferred INTEGER
)
RETURNS TIMESTAMP WITH TIME ZONE
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH candidates AS (
        SELECT DISTINCT ((wall AT TIME ZONE 'UTC') - ((probe AT TIME ZONE ZONE) - (probe AT TIME
        ZONE 'UTC'))) AS instant
        FROM (VALUES ((wall AT TIME ZONE ZONE)-INTERVAL '24 hours'), (wall AT TIME ZONE ZONE),
        ((wall AT TIME ZONE ZONE)+INTERVAL '24 hours')) AS probes(probe)
    )
    SELECT COALESCE(
        (SELECT instant FROM candidates WHERE instant AT TIME ZONE ZONE = wall
        ORDER BY (extract(epoch FROM wall-(instant AT TIME ZONE 'UTC'))/60 = preferred) DESC NULLS
        LAST,
        CASE WHEN rule->>'dstFoldPolicy' = 'later' THEN instant END DESC, instant ASC LIMIT 1),
        CASE WHEN rule->>'dstGapPolicy' = 'shift_forward'
        AND ((wall AT TIME ZONE ZONE) AT TIME ZONE ZONE)-wall BETWEEN INTERVAL '0'
        AND INTERVAL '3 hours'
        THEN wall AT TIME ZONE ZONE END)
$$;
