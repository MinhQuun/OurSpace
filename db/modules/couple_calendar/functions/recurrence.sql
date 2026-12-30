-- Couple Calendar / Recurrence

CREATE FUNCTION app_internal.apply_calendar_occurrence_change(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_day DATE,
    p_scope TEXT,
    p_expected JSONB,
    p_changes JSONB,
    p_move DATE,
    p_cancel BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    e couple_calendar.events%ROWTYPE;
    rule JSONB;
    clocks JSONB := p_changes->'timing';
    pending UUID[];
    target record;
    day_key DATE;
    start_wall TIMESTAMP;
    end_wall TIMESTAMP;
    first_instant TIMESTAMPTZ;
    last_instant TIMESTAMPTZ;
    keep_first BOOLEAN;
BEGIN
    IF clocks IS NULL AND p_move IS NULL THEN
        RETURN app_internal.record_calendar_occurrence_change(p_hash, p_command, p_event, p_day,
            p_scope, p_expected, p_changes, p_move, p_cancel);
    END IF;
    IF actor IS NULL OR NOT app_internal.can_manage_calendar_event(p_hash, p_event) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.lock_calendar_write(p_hash, p_event);
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event FOR UPDATE;
    SELECT recurrence_rule INTO rule FROM couple_calendar.event_series
        WHERE event_id = p_event FOR UPDATE;
    IF EXISTS (SELECT FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command) THEN
        RETURN app_internal.record_calendar_occurrence_change(p_hash, p_command, p_event, p_day,
            p_scope, p_expected, p_changes, p_move, p_cancel);
    END IF;
    IF clocks IS NOT NULL AND (e.is_all_day OR jsonb_typeof(clocks) <> 'object'
        OR NOT (clocks ?& ARRAY['start', 'end']) OR clocks-'start'-'end' <> '{}'::JSONB
        OR COALESCE(clocks->>'start', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
        OR (e.end_local IS NULL) IS DISTINCT FROM (clocks->'end' = 'null'::JSONB)
        OR (e.end_local IS NOT NULL AND COALESCE(clocks->>'end', '') !~
        '^([01][0-9]|2[0-3]):[0-5][0-9]$')) THEN
        RAISE EXCEPTION 'invalid occurrence clock' USING ERRCODE = '22023';
    END IF;

    -- Snapshot only enabled pending rows before the existing invalidation triggers.
    -- A processed, revoked, disabled or skipped configuration must never restart.
    SELECT array_agg(id) INTO pending FROM (
        SELECT id FROM couple_calendar.event_reminder_configs
        WHERE event_id = p_event AND enabled AND state IN ('scheduled', 'deferred')
        AND (p_scope = 'entire_series' OR occurrence_date = p_day OR (p_scope = 'this_and_following'
        AND occurrence_date > p_day))
        ORDER BY starts_at, offset_minutes DESC, id FOR UPDATE
    ) LOCKED;
    PERFORM app_internal.record_calendar_occurrence_change(p_hash, p_command, p_event, p_day,
        p_scope, p_expected, p_changes, p_move, p_cancel);

    IF e.is_all_day THEN
        WITH zones AS (
            SELECT c.id, COALESCE(pref.timezone, 'Asia/Ho_Chi_Minh') AS ZONE
            FROM couple_calendar.event_reminder_configs c
            LEFT JOIN account_platform.personal_preferences pref ON pref.user_id = c.recipient_id
            WHERE c.id = ANY(pending)
        )
        UPDATE couple_calendar.event_reminder_configs c SET
        starts_at = p_move::TIMESTAMP AT TIME ZONE z.zone,
            ends_at = (p_move+COALESCE(e.end_date-e.start_date, 0)+1)::TIMESTAMP AT TIME ZONE z.zone,
            enabled = TRUE, state = 'scheduled'
        FROM zones z WHERE z.id = c.id AND p_move::TIMESTAMP AT TIME ZONE z.zone > now();
        RETURN TRUE;
    END IF;
    IF p_move IS NOT NULL THEN
        SELECT d.changes->'timing' INTO clocks FROM couple_calendar.event_occurrence_edits d
        WHERE d.series_event_id = p_event AND d.changes ? 'timing'
            AND (d.scope = 'entire_series' OR d.original_date = p_day
            OR (d.scope = 'this_and_following' AND d.original_date < p_day))
        ORDER BY d.created_at DESC, d.command_id DESC LIMIT 1;
    END IF;
    FOR target IN
    SELECT p_day AS original_date
    UNION
    SELECT c.occurrence_date FROM couple_calendar.event_reminder_configs c
        WHERE c.id = ANY(pending)
    LOOP
        SELECT COALESCE(x.override_start_date, target.original_date) INTO day_key
        FROM couple_calendar.event_occurrence_exceptions x
        WHERE x.series_event_id = p_event AND x.original_date = target.original_date;
        day_key := COALESCE(day_key, target.original_date);
        keep_first := target.original_date = e.start_date AND day_key = e.start_date;
        start_wall := day_key+COALESCE((clocks->>'start')::TIME, e.start_local::TIME);
        end_wall := (day_key+(e.end_local::DATE-e.start_date))+COALESCE((clocks->>'end')::TIME, e.end_local::TIME);
        first_instant := app_internal.calendar_wall_instant(start_wall, e.time_zone, rule,
            CASE WHEN keep_first AND start_wall = e.start_local THEN e.start_offset_minutes END);
        end_wall := end_wall+((first_instant AT TIME ZONE e.time_zone)-start_wall);
        last_instant := app_internal.calendar_wall_instant(end_wall, e.time_zone, rule,
            CASE WHEN keep_first AND end_wall = e.end_local THEN e.end_offset_minutes END);
        IF first_instant IS NULL OR (e.end_local IS NOT NULL AND (last_instant IS NULL
            OR last_instant <= first_instant)) THEN
            IF target.original_date = p_day THEN
                RAISE EXCEPTION 'invalid selected occurrence clock'
                    USING ERRCODE = '22023';
            END IF;
            CONTINUE;
        END IF;
        UPDATE couple_calendar.event_reminder_configs SET starts_at = first_instant, ends_at =
            last_instant,
            enabled = TRUE, state = 'scheduled'
        WHERE id = ANY(pending) AND occurrence_date = target.original_date
            AND first_instant > now() AND last_instant IS NOT NULL;
    END LOOP;
    RETURN TRUE;
END
$_$;

CREATE FUNCTION app_internal.calendar_apply_pattern()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    pattern JSONB := NEW.changes->'pattern';
    anchor DATE;
    candidate DATE;
    cutoff DATE;
    step INTEGER := 0;
BEGIN
    SELECT CASE WHEN NEW.scope = 'entire_series' THEN e.start_date
        ELSE NEW.original_date END
    INTO anchor FROM couple_calendar.events e WHERE e.id = NEW.series_event_id;
    IF NEW.scope = 'this_occurrence' OR NEW.changes-'pattern' <> '{}'::JSONB
        OR jsonb_typeof(pattern) <> 'object'
        OR pattern-ARRAY['frequency', 'interval', 'count', 'endDate'] <> '{}'::JSONB
        OR COALESCE(pattern->>'frequency', '') NOT IN ('daily', 'weekly', 'monthly', 'yearly')
        OR jsonb_typeof(pattern->'interval') IS DISTINCT FROM 'number'
        OR pattern->>'interval' !~ '^[1-9][0-9]?$' OR (pattern->>'interval')::INTEGER > 52
        OR (pattern ? 'count' AND (pattern ? 'endDate' OR jsonb_typeof(pattern->'count') <> 'number'
        OR pattern->>'count' !~ '^[1-9][0-9]{0,3}$' OR (pattern->>'count')::INTEGER > 1000))
        OR (pattern ? 'endDate' AND (jsonb_typeof(pattern->'endDate') <> 'string'
        OR pattern->>'endDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR (pattern->>'endDate')::DATE <
        anchor)) THEN
        RAISE EXCEPTION 'invalid recurrence pattern' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE((recurrence_rule->>'endDate')::DATE, 'infinity'::DATE) INTO cutoff
    FROM couple_calendar.event_series WHERE event_id = NEW.series_event_id;
    -- Stop at the first usable day. Never scan an unbounded recurrence.
    LOOP
        candidate := CASE pattern->>'frequency'
        WHEN 'daily' THEN anchor+step
        WHEN 'weekly' THEN anchor+7*step
        WHEN 'monthly' THEN (anchor+make_interval(months => step))::DATE
        WHEN 'yearly' THEN (anchor+make_interval(years => step))::DATE END;
        IF candidate > DATE '9999-12-31' OR candidate > cutoff OR NOT app_internal.calendar_pattern_matches
            (anchor, pattern, candidate) THEN
            RAISE EXCEPTION 'no remaining occurrences' USING ERRCODE = '22023';
        END IF;
        EXIT WHEN app_internal.calendar_pattern_slot_available(NEW.series_event_id, candidate);
        step := step+(pattern->>'interval')::INTEGER;
    END LOOP;

    PERFORM FROM couple_calendar.event_reminder_configs c
    WHERE c.event_id = NEW.series_event_id AND c.occurrence_date >= anchor
        AND NOT app_internal.calendar_pattern_matches(anchor, pattern, c.occurrence_date)
    ORDER BY c.starts_at, c.offset_minutes DESC, c.id FOR UPDATE;
    -- The old key remains in history. Never move private reminder settings
    -- or source links to an unrelated day just because the ordinal matches.
    WITH retired AS (
        UPDATE couple_calendar.event_reminder_configs c SET enabled = FALSE,
        state = CASE WHEN state = 'processed' THEN state ELSE 'cancelled' END
        WHERE c.event_id = NEW.series_event_id AND c.occurrence_date >= anchor
        AND NOT app_internal.calendar_pattern_matches(anchor, pattern, c.occurrence_date)
        RETURNING c.id, c.recipient_id
    )
    UPDATE account_platform.notifications n SET hidden_at = now()
    FROM retired r WHERE n.recipient_id = r.recipient_id AND n.dedup_key = 'm05:' || r.id::TEXT
        AND n.hidden_at IS NULL;
    RETURN NEW;
END
$_$;

CREATE FUNCTION app_internal.calendar_pattern_matches(
    anchor DATE,
    pattern JSONB,
    day_key DATE
)
RETURNS BOOLEAN
LANGUAGE sql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH distance AS (
        SELECT (extract(year FROM day_key)-extract(year FROM anchor))::INTEGER AS years,
        (extract(month FROM day_key)-extract(month FROM anchor))::INTEGER AS months
    ), periods AS (
        SELECT CASE pattern->>'frequency'
        WHEN 'daily' THEN day_key-anchor
        WHEN 'weekly' THEN (day_key-anchor)/7
        WHEN 'monthly' THEN years*12+months
        WHEN 'yearly' THEN years END AS period
        FROM distance
    )
    SELECT day_key >= anchor AND day_key <= COALESCE((pattern->>'endDate')::DATE, 'infinity'::DATE)
        AND period%(pattern->>'interval')::INTEGER = 0
        AND (NOT pattern ? 'count' OR period/(pattern->>'interval')::INTEGER < (pattern->>'count')::INTEGER)
        AND day_key = CASE pattern->>'frequency'
    WHEN 'daily' THEN anchor+period
    WHEN 'weekly' THEN anchor+period*7
    WHEN 'monthly' THEN (anchor+make_interval(months => period))::DATE
    WHEN 'yearly' THEN (anchor+make_interval(years => period))::DATE END
    FROM periods
$$;

CREATE FUNCTION app_internal.calendar_occurrence_impact(p_hash TEXT, p_event UUID, p_day DATE)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH series AS MATERIALIZED (
        SELECT e.id, e.version AS event_version, s.version AS series_version,
        e.start_date, (s.recurrence_rule->>'endDate')::DATE AS last_date
        FROM couple_calendar.events e JOIN couple_calendar.event_series s ON s.event_id = e.id
        WHERE e.id = p_event AND e.status IN ('tentative', 'confirmed')
        AND app_internal.can_manage_calendar_event(p_hash, e.id)
        AND p_day BETWEEN e.start_date AND COALESCE((s.recurrence_rule->>'endDate')::DATE,
        'infinity'::DATE)
    ), facts AS MATERIALIZED (
        SELECT x.original_date AS day, CASE WHEN x.is_cancelled THEN 'cancelled'
        ELSE 'moved' END AS kind
        FROM couple_calendar.event_occurrence_exceptions x JOIN series s ON s.id = x.series_event_id
        UNION ALL
        SELECT DISTINCT d.original_date, 'edited'
        FROM couple_calendar.event_occurrence_edits d JOIN series s ON s.id = d.series_event_id
        WHERE d.scope = 'this_occurrence'
        UNION ALL
        SELECT c.occurrence_date, 'reminder'
        FROM couple_calendar.event_reminder_configs c JOIN series s ON s.id = c.event_id
        WHERE c.recipient_id = app_internal.session_actor(p_hash) AND c.enabled
        AND c.state IN ('scheduled', 'deferred')
        UNION ALL
        SELECT l.occurrence_key, l.source_module
        FROM series s CROSS JOIN LATERAL app_internal.list_calendar_event_sources(p_hash, s.id) l
        UNION ALL
        SELECT NULL::DATE, 'M02'
        FROM series s CROSS JOIN LATERAL app_internal.list_calendar_event_media(p_hash, s.id) m
    )
    SELECT jsonb_object_agg(bounds.scope, jsonb_build_object(
        'originalDate', p_day, 'scope', bounds.scope, 'eventVersion', s.event_version::TEXT,
        'seriesVersion', s.series_version::TEXT, 'moved', totals.moved, 'cancelled', totals.cancelled,
        'edited', totals.edited, 'reminders', totals.reminders, 'plans', totals.plans,
        'activities', totals.activities, 'references', totals.other_links))
    FROM series s
    CROSS JOIN LATERAL (VALUES
        ('this_occurrence', p_day, p_day),
        ('this_and_following', p_day, s.last_date),
        ('entire_series', s.start_date, s.last_date)
    ) bounds(scope, first_day, last_day)
    CROSS JOIN LATERAL (
        SELECT count(*) FILTER (WHERE kind = 'moved') AS moved,
        count(*) FILTER (WHERE kind = 'cancelled') AS cancelled,
        count(*) FILTER (WHERE kind = 'edited') AS edited,
        count(*) FILTER (WHERE kind = 'reminder') AS reminders,
        count(*) FILTER (WHERE kind = 'M03') AS plans,
        count(*) FILTER (WHERE kind = 'M04') AS activities,
        count(*) FILTER (WHERE kind IN ('M01', 'M02')) AS other_links
        FROM facts WHERE day IS NULL OR day BETWEEN bounds.first_day
        AND COALESCE(bounds.last_day, 'infinity'::DATE)
    ) totals
$$;

CREATE FUNCTION app_internal.calendar_pattern_slot_available(p_event UUID, p_day DATE)
RETURNS BOOLEAN
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    e couple_calendar.events%ROWTYPE;
    rule JSONB;
    day_key DATE;
    clocks JSONB;
    start_wall TIMESTAMP;
    end_wall TIMESTAMP;
    first_instant TIMESTAMPTZ;
    last_instant TIMESTAMPTZ;
BEGIN
    SELECT CASE WHEN x.is_cancelled THEN NULL ELSE x.override_start_date END INTO day_key
    FROM couple_calendar.event_occurrence_exceptions x
    WHERE x.series_event_id = p_event AND x.original_date = p_day;
    IF NOT FOUND THEN
        day_key := p_day;
    END IF;
    IF day_key IS NULL THEN
        RETURN FALSE;
    END IF;
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event;
    IF e.is_all_day THEN
        RETURN TRUE;
    END IF;
    SELECT recurrence_rule INTO rule FROM couple_calendar.event_series
        WHERE event_id = p_event;
    SELECT d.changes->'timing' INTO clocks FROM couple_calendar.event_occurrence_edits d
    WHERE d.series_event_id = p_event AND d.changes ? 'timing'
        AND (d.scope = 'entire_series' OR d.original_date = p_day OR (d.scope = 'this_and_following'
        AND d.original_date < p_day))
    ORDER BY d.created_at DESC, d.command_id DESC LIMIT 1;
    start_wall := day_key+COALESCE((clocks->>'start')::TIME, e.start_local::TIME);
    end_wall := (day_key+(e.end_local::DATE-e.start_date))+COALESCE((clocks->>'end')::TIME, e.end_local::TIME);
    first_instant := app_internal.calendar_wall_instant(start_wall, e.time_zone, rule,
        CASE WHEN p_day = e.start_date AND start_wall = e.start_local THEN e.start_offset_minutes
        END);
    IF first_instant IS NULL THEN
        RETURN FALSE;
    END IF;
    IF e.end_local IS NULL THEN
        RETURN TRUE;
    END IF;
    end_wall := end_wall+((first_instant AT TIME ZONE e.time_zone)-start_wall);
    last_instant := app_internal.calendar_wall_instant(end_wall, e.time_zone, rule,
        CASE WHEN p_day = e.start_date AND end_wall = e.end_local THEN e.end_offset_minutes END);
    RETURN last_instant IS NOT NULL AND first_instant < last_instant;
END
$$;

CREATE FUNCTION app_internal.calendar_rule_segments(p_hash TEXT, p_event UUID)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH revisions AS (
        SELECT CASE WHEN d.scope = 'entire_series' THEN e.start_date
        ELSE d.original_date END AS anchor,
        d.changes->'pattern' AS rule, d.created_at, d.command_id
        FROM couple_calendar.event_occurrence_edits d
        JOIN couple_calendar.events e ON e.id = d.series_event_id
        WHERE d.series_event_id = p_event AND d.changes ? 'pattern'
        AND app_internal.can_read_resource(p_hash, p_event)
    ), ordered AS (
        SELECT *, min(anchor) OVER (ORDER BY created_at DESC, command_id DESC
        ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS next_cut
        FROM revisions
    )
    SELECT COALESCE(jsonb_agg(jsonb_build_object('from', anchor, 'rule', rule)
        ORDER BY anchor)
        FILTER (WHERE next_cut IS NULL OR anchor < next_cut), '[]'::JSONB)
        FROM ordered
$$;

CREATE FUNCTION app_internal.check_calendar_series_end()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NEW.recurrence_rule ? 'endDate' AND (
        NEW.recurrence_rule->>'endDate' IS NULL OR
        (NEW.recurrence_rule->>'endDate')::DATE < (
        SELECT start_date FROM couple_calendar.events WHERE id = NEW.event_id
    )
    ) THEN
        RAISE EXCEPTION 'series end precedes start' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
EXCEPTION
    WHEN invalid_datetime_format OR datetime_field_overflow THEN
        RAISE EXCEPTION 'invalid series end date' USING ERRCODE = '22023';
    END;
$$;

CREATE FUNCTION app_internal.drop_calendar_schedule_proposal()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    NEW.pending_schedule := NULL;
    NEW.proposed_source_version := NULL;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.list_calendar_event_occurrence_edits(
    p_session_hash TEXT,
    p_series_event_id UUID,
    p_from DATE,
    p_through DATE
)
RETURNS TABLE(
    scope TEXT,
    original_date DATE,
    changes JSONB,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT edit.scope, edit.original_date, edit.changes, edit.created_at
    FROM couple_calendar.event_occurrence_edits edit
    JOIN couple_calendar.events e ON e.id = edit.series_event_id
    LEFT JOIN couple_calendar.event_occurrence_exceptions x
    ON x.series_event_id = edit.series_event_id AND x.original_date = edit.original_date
    WHERE edit.series_event_id = p_series_event_id
        AND app_internal.can_read_resource(p_session_hash, e.id)
        AND p_through BETWEEN p_from AND p_from+366
        AND (edit.scope = 'entire_series'
        OR (edit.scope = 'this_and_following' AND (edit.original_date <= p_through
        OR EXISTS (
        SELECT FROM couple_calendar.event_occurrence_exceptions moved
        WHERE moved.series_event_id = e.id AND moved.original_date >= edit.original_date
        AND moved.override_start_date <= p_through)))
        OR (edit.scope = 'this_occurrence' AND COALESCE(x.override_start_date, edit.original_date)
        BETWEEN p_from-(COALESCE(e.end_date, e.end_local::DATE, e.start_date)-e.start_date)
        AND p_through))
    ORDER BY edit.created_at, edit.command_id
$$;

CREATE FUNCTION app_internal.list_calendar_event_recurrence(
    p_session_hash TEXT,
    p_from DATE,
    p_through DATE
)
RETURNS TABLE(
    event_id UUID,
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
    recurrence_rule JSONB,
    exceptions JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.event_id, e.id, e.title, e.category, e.description, e.status, e.is_all_day, e.start_date,
        e.end_date,
        e.time_zone, e.start_local, e.start_at, e.start_offset_minutes, e.end_local, e.end_at, e.end_offset_minutes,
        e.created_at, e.updated_at, e.version, s.recurrence_rule, COALESCE(x.exceptions, '{}'::JSONB)
    FROM couple_calendar.event_series s
    JOIN couple_calendar.events e ON e.id = s.event_id
    JOIN account_platform.resources r ON r.id = e.id AND r.module = 'M05'
        AND r.kind = 'event'
    CROSS JOIN LATERAL (
        SELECT p_from-(COALESCE(e.end_date, e.end_local::DATE, e.start_date)-e.start_date) AS
        earliest
    ) bounds
    LEFT JOIN LATERAL (
        SELECT jsonb_object_agg(to_char(exception.original_date, 'YYYY-MM-DD'),
        jsonb_build_object('startDate', COALESCE(exception.override_start_date, exception.original_date),
        'cancelled', exception.is_cancelled)) AS exceptions
        FROM couple_calendar.event_occurrence_exceptions EXCEPTION
        WHERE exception.series_event_id = s.event_id AND (
        exception.original_date BETWEEN bounds.earliest AND p_through
        OR exception.override_start_date BETWEEN bounds.earliest AND p_through
    )
    ) x ON TRUE
    WHERE app_internal.can_read_resource(p_session_hash, s.event_id)
        AND p_from IS NOT NULL AND p_through IS NOT NULL AND p_through >= p_from
        AND p_through <= p_from+366
        AND (e.start_date <= p_through OR x.exceptions IS NOT NULL)
$$;

CREATE FUNCTION app_internal.record_calendar_occurrence_change(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_day DATE,
    p_scope TEXT,
    p_expected JSONB,
    p_changes JSONB,
    p_move DATE,
    p_cancel BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    current_impact JSONB;
BEGIN
    IF actor IS NULL OR NOT app_internal.can_manage_calendar_event(p_hash, p_event) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    IF p_scope IS NULL OR p_scope NOT IN ('this_occurrence', 'this_and_following', 'entire_series')
        OR (p_expected IS NOT NULL AND jsonb_typeof(p_expected) IS DISTINCT
        FROM 'object')
        OR (p_changes IS NOT NULL AND (p_cancel IS NOT NULL OR p_move IS NOT NULL)) THEN
        RAISE EXCEPTION 'invalid calendar preview' USING ERRCODE = '22023';
    END IF;
    PERFORM app_internal.lock_calendar_write(p_hash, p_event);
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    PERFORM FROM couple_calendar.events WHERE id = p_event FOR UPDATE;
    PERFORM FROM couple_calendar.event_series WHERE event_id = p_event FOR UPDATE;
    IF NOT app_internal.can_manage_calendar_event(p_hash, p_event) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command) THEN
        IF NOT app_internal.calendar_matches_segment(p_event, p_day) THEN
            RAISE EXCEPTION 'calendar preview changed' USING ERRCODE = '40001';
        END IF;
        current_impact := app_internal.calendar_occurrence_impact(p_hash, p_event, p_day)->p_scope;
        IF current_impact IS NULL AND p_day > (SELECT (recurrence_rule->>'endDate')::DATE
            FROM couple_calendar.event_series WHERE event_id = p_event) THEN
            RAISE EXCEPTION 'occurrence outside series' USING ERRCODE = '22023';
        END IF;
        IF p_changes ? 'status' THEN
            RAISE EXCEPTION 'use calendar lifecycle command' USING ERRCODE = '22023';
        END IF;
        IF p_expected IS NULL OR current_impact IS DISTINCT FROM p_expected
            OR EXISTS (
            SELECT FROM couple_calendar.event_occurrence_exceptions
            WHERE series_event_id = p_event AND original_date = p_day
            AND is_cancelled
        ) THEN
            RAISE EXCEPTION 'calendar preview changed' USING ERRCODE = '40001';
        END IF;
    END IF;
    IF p_changes IS NOT NULL THEN
        RETURN app_internal.set_calendar_event_occurrence_edit(p_hash, p_command, p_event, p_day,
            p_scope, p_changes);
    END IF;
    RETURN app_internal.set_calendar_event_occurrence_scope(p_hash, p_command, p_event, p_day,
        p_scope, p_move, p_cancel);
END
$$;

CREATE FUNCTION app_internal.register_calendar_event_with_recurrence(
    p_session_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_category TEXT,
    p_description TEXT,
    p_status TEXT,
    p_is_all_day BOOLEAN,
    p_start_date DATE,
    p_end_date DATE,
    p_time_zone TEXT,
    p_start_local TIMESTAMP WITHOUT TIME ZONE,
    p_start_at TIMESTAMP WITH TIME ZONE,
    p_start_offset_minutes SMALLINT,
    p_end_local TIMESTAMP WITHOUT TIME ZONE,
    p_end_at TIMESTAMP WITH TIME ZONE,
    p_end_offset_minutes SMALLINT,
    p_recurrence_rule JSONB
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_event_id UUID;
    existing_rule JSONB;
    actor UUID;
    rule_hash TEXT;
    prior_hash TEXT;
BEGIN
    IF p_recurrence_rule IS NOT NULL THEN
        IF jsonb_typeof(p_recurrence_rule) <> 'object'
            OR p_recurrence_rule->>'frequency' NOT IN ('daily', 'weekly', 'monthly', 'yearly',
            'custom')
            OR COALESCE((p_recurrence_rule->>'interval')::INTEGER, 0) NOT BETWEEN 1
            AND 52
            OR (p_recurrence_rule ? 'count' AND p_recurrence_rule ? 'endDate')
            OR (p_recurrence_rule ? 'count' AND COALESCE((p_recurrence_rule->>'count')::INTEGER, 0)
            NOT BETWEEN 1 AND 1000)
            OR (p_recurrence_rule ? 'endDate' AND (p_recurrence_rule->>'endDate') !~
            '^\d{4}-\d{2}-\d{2}$')
            OR (p_recurrence_rule->>'frequency' = 'custom' AND p_recurrence_rule->>'unit' NOT IN (
            'day', 'week', 'month', 'year')) THEN
            RAISE EXCEPTION 'invalid recurrence rule' USING ERRCODE = '22023';
        END IF;
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    rule_hash := encode(sha256(convert_to(COALESCE(p_recurrence_rule, 'null'::JSONB)::TEXT, 'UTF8')),
        'hex');
    SELECT request_hash INTO prior_hash FROM couple_calendar.event_recurrence_commands
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND AND prior_hash <> rule_hash THEN
        RAISE EXCEPTION 'recurrence command conflict' USING ERRCODE = '40001';
    END IF;
    v_event_id := app_internal.register_calendar_event(
        p_session_hash, p_command, p_title, p_category, p_description, p_status, p_is_all_day,
        p_start_date, p_end_date, p_time_zone, p_start_local, p_start_at, p_start_offset_minutes,
        p_end_local, p_end_at, p_end_offset_minutes
    );
    INSERT INTO couple_calendar.event_recurrence_commands(actor_id, command_id, request_hash,
        event_id)
    VALUES (actor, p_command, rule_hash, v_event_id) ON CONFLICT(actor_id, command_id) DO NOTHING;
    SELECT request_hash INTO prior_hash FROM couple_calendar.event_recurrence_commands
    WHERE actor_id = actor AND command_id = p_command;
    IF prior_hash <> rule_hash THEN
        RAISE EXCEPTION 'recurrence command conflict' USING ERRCODE = '40001';
    END IF;
    IF p_recurrence_rule IS NOT NULL THEN
        SELECT recurrence_rule INTO existing_rule FROM couple_calendar.event_series
            WHERE event_series.event_id = v_event_id;
        IF FOUND AND existing_rule <> p_recurrence_rule THEN
            RAISE EXCEPTION 'recurrence command conflict' USING ERRCODE = '40001';
        END IF;
        INSERT INTO couple_calendar.event_series(event_id, recurrence_rule)
        VALUES (v_event_id, p_recurrence_rule) ON CONFLICT(event_id) DO NOTHING;
    END IF;
    RETURN v_event_id;
END;
$_$;

CREATE FUNCTION app_internal.register_calendar_event_with_recurrence(
    p_hash TEXT,
    p_command UUID,
    p_title TEXT,
    p_category TEXT,
    p_description TEXT,
    p_status TEXT,
    p_is_all_day BOOLEAN,
    p_start_date DATE,
    p_end_date DATE,
    p_time_zone TEXT,
    p_start_local TIMESTAMP WITHOUT TIME ZONE,
    p_start_at TIMESTAMP WITH TIME ZONE,
    p_start_offset_minutes SMALLINT,
    p_end_local TIMESTAMP WITHOUT TIME ZONE,
    p_end_at TIMESTAMP WITH TIME ZONE,
    p_end_offset_minutes SMALLINT,
    p_rule JSONB,
    p_location TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    new_id UUID;
    replay BOOLEAN;
    digest BYTEA;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    p_location := NULLIF(btrim(p_location), '');
    IF p_command IS NULL OR length(p_location) > 300 THEN
        RAISE EXCEPTION 'invalid event details' USING ERRCODE = '22023';
    END IF;
    digest := sha256(convert_to(p_location, 'UTF8'));
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    SELECT EXISTS (SELECT FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command) INTO replay;
    new_id := app_internal.register_calendar_event_with_recurrence(
        p_hash, p_command, p_title, p_category, p_description, p_status, p_is_all_day, p_start_date,
        p_end_date,
        p_time_zone, p_start_local, p_start_at, p_start_offset_minutes, p_end_local, p_end_at,
        p_end_offset_minutes, p_rule
    );
    IF replay THEN
        IF (SELECT location_hash FROM couple_calendar.event_recurrence_commands
            WHERE actor_id = actor AND command_id = p_command) IS DISTINCT
            FROM digest THEN
            RAISE EXCEPTION 'location command conflict' USING ERRCODE = '40001';
        END IF;
    ELSIF p_location IS NOT NULL THEN
        UPDATE couple_calendar.event_recurrence_commands SET location_hash = digest
        WHERE actor_id = actor AND command_id = p_command;
        UPDATE couple_calendar.events SET location = p_location WHERE id = new_id;
        UPDATE couple_calendar.event_revisions SET snapshot = snapshot || jsonb_build_object(
            'location', p_location)
        WHERE event_id = new_id AND revision = 1 AND action = 'created';
    END IF;
    RETURN new_id;
END;
$$;

CREATE FUNCTION app_internal.set_calendar_event_exception(
    p_session_hash TEXT,
    p_command UUID,
    p_series_event_id UUID,
    p_original_date DATE,
    p_override_start_date DATE,
    p_is_cancelled BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    PERFORM app_internal.lock_calendar_write($1, $3);
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_series_event_id IS NULL
        OR p_original_date IS NULL
        OR p_is_cancelled IS NULL OR (p_is_cancelled AND p_override_start_date IS NOT NULL) THEN
        RAISE EXCEPTION 'invalid recurrence exception' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM account_platform.resources resource
        WHERE resource.id = p_series_event_id AND resource.deleted_at IS NULL
        AND (resource.owner_id = actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants grant_row
        JOIN account_platform.couple_spaces space_row ON space_row.id = grant_row.space_id
        WHERE grant_row.resource_id = resource.id AND grant_row.grantee_id = actor
        AND grant_row.role = 'editor' AND grant_row.revoked_at IS NULL
        AND space_row.state = 'active'
    ))
    ) OR NOT EXISTS (SELECT 1 FROM couple_calendar.event_series WHERE event_id = p_series_event_id)
        THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    PERFORM 1 FROM couple_calendar.event_series WHERE event_id = p_series_event_id FOR UPDATE;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_series_event_id, p_original_date,
        p_override_start_date, p_is_cancelled)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.event.exception'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar exception command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN TRUE;
    END IF;
    IF NOT p_is_cancelled AND EXISTS (
        SELECT 1 FROM couple_calendar.event_occurrence_exceptions exception_row
        WHERE exception_row.series_event_id = p_series_event_id
        AND exception_row.original_date = p_original_date AND exception_row.is_cancelled
    ) THEN
        RAISE EXCEPTION 'occurrence was cancelled concurrently' USING ERRCODE = '40001';
    END IF;
    INSERT INTO couple_calendar.event_occurrence_exceptions(series_event_id, original_date,
        override_start_date, is_cancelled, created_by)
    VALUES (p_series_event_id, p_original_date, p_override_start_date, p_is_cancelled, actor)
    ON CONFLICT(series_event_id, original_date) DO UPDATE SET
    override_start_date = excluded.override_start_date, is_cancelled = excluded.is_cancelled,
        updated_at = clock_timestamp(), version = couple_calendar.event_occurrence_exceptions.version
        +1;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.event.exception', fingerprint, p_series_event_id);
    INSERT INTO couple_calendar.occurrence_history(actor_id, command_id, scope, original_date,
        cancelled)
    VALUES (actor, p_command, 'this_occurrence', p_original_date, p_is_cancelled);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.event.exception',
        p_series_event_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    SELECT gen_random_uuid(), actor, p_command, 'M05', s.event_id, s.version+1,
        'calendar.event.exception'
    FROM couple_calendar.event_series s WHERE s.event_id = p_series_event_id;
    UPDATE couple_calendar.event_series SET updated_at = clock_timestamp(), version = version+1
        WHERE event_id = p_series_event_id;
    RETURN TRUE;
END;
$_$;

CREATE FUNCTION app_internal.set_calendar_event_occurrence_edit(
    p_session_hash TEXT,
    p_command UUID,
    p_series_event_id UUID,
    p_original_date DATE,
    p_scope TEXT,
    p_changes JSONB
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    root_date DATE;
    event_revision BIGINT;
BEGIN
    PERFORM app_internal.lock_calendar_write($1, $3);
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_series_event_id IS NULL
        OR p_original_date IS NULL
        OR p_scope IS NULL OR p_scope NOT IN ('this_occurrence', 'this_and_following',
        'entire_series')
        OR jsonb_typeof(p_changes) IS DISTINCT FROM 'object' OR p_changes = '{}'::JSONB
        OR EXISTS (SELECT 1 FROM jsonb_object_keys(p_changes) AS keys(KEY)
        WHERE KEY NOT IN ('title', 'category', 'description', 'status', 'timing', 'pattern'))
        OR (p_changes ? 'title' AND (jsonb_typeof(p_changes->'title') <> 'string'
        OR length(btrim(p_changes->>'title')) NOT BETWEEN 1 AND 160))
        OR (p_changes ? 'category' AND (jsonb_typeof(p_changes->'category') <> 'string'
        OR p_changes->>'category' NOT IN ('couple_date', 'anniversary', 'birthday', 'trip',
        'personal', 'appointment', 'custom')))
        OR (p_changes ? 'description' AND p_changes->'description' <> 'null'::JSONB
        AND (jsonb_typeof(p_changes->'description') <> 'string' OR length(p_changes->>'description')
        > 4000))
        OR (p_changes ? 'status' AND (jsonb_typeof(p_changes->'status') <> 'string'
        OR p_changes->>'status' NOT IN ('tentative', 'confirmed', 'completed', 'cancelled'))) THEN
        RAISE EXCEPTION 'invalid occurrence edit' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM account_platform.resources resource
        WHERE resource.id = p_series_event_id AND resource.deleted_at IS NULL
        AND (resource.owner_id = actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants grant_row
        JOIN account_platform.couple_spaces space_row ON space_row.id = grant_row.space_id
        WHERE grant_row.resource_id = resource.id AND grant_row.grantee_id = actor
        AND grant_row.role = 'editor' AND grant_row.revoked_at IS NULL
        AND space_row.state = 'active'
    ))
    ) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    SELECT e.start_date INTO root_date FROM couple_calendar.events e
    JOIN couple_calendar.event_series s ON s.event_id = e.id WHERE e.id = p_series_event_id FOR
        UPDATE OF s;
    IF root_date IS NULL OR p_original_date < root_date THEN
        RAISE EXCEPTION 'calendar series unavailable' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_series_event_id, p_original_date,
        p_scope, p_changes)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.event.occurrence_edit'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar occurrence edit command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN TRUE;
    END IF;
    INSERT INTO couple_calendar.event_occurrence_edits(series_event_id, command_id, scope,
        original_date, changes, created_by)
    VALUES (p_series_event_id, p_command, p_scope, p_original_date, p_changes, actor);
    UPDATE couple_calendar.event_series SET updated_at = clock_timestamp(), version = version+1
        WHERE event_id = p_series_event_id RETURNING version INTO event_revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.event.occurrence_edit', fingerprint,
        p_series_event_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.event.occurrence_edit',
        p_series_event_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', p_series_event_id, event_revision,
        'calendar.event.occurrence_edit');
    RETURN TRUE;
END;
$_$;

CREATE FUNCTION app_internal.set_calendar_event_occurrence_scope(
    p_session_hash TEXT,
    p_command UUID,
    p_series_event_id UUID,
    p_original_date DATE,
    p_scope TEXT,
    p_override_start_date DATE,
    p_is_cancelled BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    series_row couple_calendar.event_series%ROWTYPE;
    event_start_date DATE;
    event_status TEXT;
    event_revision BIGINT;
BEGIN
    PERFORM app_internal.lock_calendar_write($1, $3);
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_series_event_id IS NULL
        OR p_original_date IS NULL
        OR p_scope IS NULL OR p_scope NOT IN ('this_occurrence', 'this_and_following',
        'entire_series')
        OR p_is_cancelled IS NULL OR (p_is_cancelled AND p_override_start_date IS NOT NULL)
        OR (NOT p_is_cancelled AND (p_scope <> 'this_occurrence' OR p_override_start_date IS NULL))
        THEN
        RAISE EXCEPTION 'invalid recurrence scope' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    SELECT start_date, status INTO event_start_date, event_status
    FROM couple_calendar.events WHERE id = p_series_event_id FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash, p_series_event_id)
        OR NOT EXISTS (
        SELECT 1 FROM account_platform.resources resource
        WHERE resource.id = p_series_event_id AND resource.deleted_at IS NULL
        AND (resource.owner_id = actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants grant_row
        JOIN account_platform.couple_spaces space_row ON space_row.id = grant_row.space_id
        WHERE grant_row.resource_id = resource.id AND grant_row.grantee_id = actor
        AND grant_row.role = 'editor' AND grant_row.revoked_at IS NULL
        AND space_row.state = 'active'
    ))
    ) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO series_row FROM couple_calendar.event_series WHERE event_id = p_series_event_id
        FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'calendar series unavailable' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_series_event_id, p_original_date,
        p_scope, p_override_start_date, p_is_cancelled)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.event.occurrence_scope'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar occurrence scope command conflict'
                USING ERRCODE = '22023';
        END IF;
        RETURN TRUE;
    END IF;
    -- Check replay first. A confirmed truncation removes the date from the rule.
    IF event_status IN ('cancelled', 'completed') THEN
        RAISE EXCEPTION 'inactive calendar series' USING ERRCODE = '40001';
    END IF;
    IF p_original_date < event_start_date OR p_original_date > (series_row.recurrence_rule->>
        'endDate')::DATE THEN
        RAISE EXCEPTION 'occurrence outside series' USING ERRCODE = '22023';
    END IF;
    IF NOT p_is_cancelled AND EXISTS (
        SELECT 1 FROM couple_calendar.event_occurrence_exceptions exception_row
        WHERE exception_row.series_event_id = p_series_event_id
        AND exception_row.original_date = p_original_date AND exception_row.is_cancelled
    ) THEN
        RAISE EXCEPTION 'occurrence was cancelled concurrently' USING ERRCODE = '40001';
    END IF;
    IF p_scope = 'this_occurrence' THEN
        INSERT INTO couple_calendar.event_occurrence_exceptions(series_event_id, original_date,
            override_start_date, is_cancelled, created_by)
        VALUES (p_series_event_id, p_original_date, p_override_start_date, p_is_cancelled, actor)
        ON CONFLICT(series_event_id, original_date) DO UPDATE SET
        override_start_date = excluded.override_start_date, is_cancelled = excluded.is_cancelled,
            updated_at = clock_timestamp(), version = couple_calendar.event_occurrence_exceptions.version
            +1;
        UPDATE couple_calendar.event_series SET updated_at = clock_timestamp(), version = version+1
            WHERE event_id = p_series_event_id;
        SELECT version INTO event_revision FROM couple_calendar.event_series
            WHERE event_id = p_series_event_id;
    ELSIF p_scope = 'this_and_following' THEN
        IF NOT p_is_cancelled OR p_original_date <= event_start_date THEN
            RAISE EXCEPTION 'invalid recurrence truncation date' USING ERRCODE = '22023';
        END IF;
        UPDATE couple_calendar.event_series
        SET recurrence_rule = (recurrence_rule-'count') || jsonb_build_object('endDate', to_char(
            p_original_date-1, 'YYYY-MM-DD')),
            updated_at = clock_timestamp(), version = version+1
        WHERE event_id = p_series_event_id;
        SELECT version INTO event_revision FROM couple_calendar.event_series
            WHERE event_id = p_series_event_id;
    ELSE
        PERFORM set_config('app.calendar_actor_id', actor::TEXT, TRUE);
        UPDATE couple_calendar.events SET status = 'cancelled', updated_at = clock_timestamp(),
            version = version+1
        WHERE id = p_series_event_id;
        -- All scopes share one outbox key space, independent of the Event version.
        UPDATE couple_calendar.event_series SET updated_at = clock_timestamp(), version = version+1
        WHERE event_id = p_series_event_id RETURNING version INTO event_revision;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.event.occurrence_scope', fingerprint,
        p_series_event_id);
    INSERT INTO couple_calendar.occurrence_history(actor_id, command_id, scope, original_date,
        cancelled)
    VALUES (actor, p_command, p_scope, p_original_date, p_is_cancelled);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.event.occurrence_scope',
        p_series_event_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', p_series_event_id, event_revision,
        'calendar.event.occurrence_scope');
    RETURN TRUE;
END;
$_$;

CREATE FUNCTION app_internal.valid_calendar_schedule(p JSONB)
RETURNS BOOLEAN
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    all_day BOOLEAN;
    start_date DATE;
    end_date DATE;
    ZONE TEXT;
    start_local TIMESTAMP WITHOUT TIME ZONE;
    start_at TIMESTAMPTZ;
    start_offset INTEGER;
    end_local TIMESTAMP WITHOUT TIME ZONE;
    end_at TIMESTAMPTZ;
    end_offset INTEGER;
BEGIN
    IF p IS NULL OR jsonb_typeof(p) <> 'array' OR jsonb_array_length(p) <> 10
        OR jsonb_typeof(p->0) <> 'boolean' THEN
        RETURN FALSE;
    END IF;
BEGIN
    all_day := (p->>0)::BOOLEAN;
    IF all_day THEN
        IF jsonb_typeof(p->1) <> 'string' OR jsonb_typeof(p->2) NOT IN ('null', 'string')
            OR (p->3) IS DISTINCT FROM 'null'::JSONB OR (p->4) IS DISTINCT
            FROM 'null'::JSONB
            OR (p->5) IS DISTINCT FROM 'null'::JSONB OR (p->6) IS DISTINCT
            FROM 'null'::JSONB
            OR (p->7) IS DISTINCT FROM 'null'::JSONB OR (p->8) IS DISTINCT
            FROM 'null'::JSONB
            OR (p->9) IS DISTINCT FROM 'null'::JSONB THEN
            RETURN FALSE;
        END IF;
        start_date := (p->>1)::DATE;
        IF (p->>2) IS NOT NULL THEN
            end_date := (p->>2)::DATE;
        END IF;
        RETURN end_date IS NULL OR end_date >= start_date;
    END IF;
    IF (p->2) IS DISTINCT FROM 'null'::JSONB OR jsonb_typeof(p->3) <> 'string'
        OR jsonb_typeof(p->1) <> 'string' OR jsonb_typeof(p->4) <> 'string'
        OR jsonb_typeof(p->5) <> 'string' OR jsonb_typeof(p->6) NOT IN ('number', 'string')
        OR jsonb_typeof(p->7) NOT IN ('null', 'string')
        OR jsonb_typeof(p->8) NOT IN ('null', 'string')
        OR jsonb_typeof(p->9) NOT IN ('null', 'number', 'string') THEN
        RETURN FALSE;
    END IF;
    IF (p->>6) !~ '^-?[0-9]{1,4}$' OR ((p->>7) IS NOT NULL AND (p->>9) !~ '^-?[0-9]{1,4}$')
        OR ((p->>7) IS NULL) <> ((p->>8) IS NULL) OR ((p->>7) IS NULL) <> ((p->>9) IS NULL) THEN
        RETURN FALSE;
    END IF;
    ZONE := p->>3;
    IF NOT EXISTS (SELECT FROM pg_timezone_names WHERE name = ZONE) THEN
        RETURN FALSE;
    END IF;
    start_date := (p->>1)::DATE;
    start_local := (p->>4)::TIMESTAMP WITHOUT TIME ZONE;
    start_at := (p->>5)::TIMESTAMPTZ;
    start_offset := (p->>6)::INTEGER;
    IF start_offset NOT BETWEEN -840 AND 840 OR start_date <> start_local::DATE
        OR start_at <> (start_local AT TIME ZONE 'UTC')-make_interval(mins => start_offset)
        OR (start_at AT TIME ZONE ZONE) <> start_local THEN
        RETURN FALSE;
    END IF;
    IF (p->>7) IS NOT NULL THEN
        end_local := (p->>7)::TIMESTAMP WITHOUT TIME ZONE;
        end_at := (p->>8)::TIMESTAMPTZ;
        end_offset := (p->>9)::INTEGER;
        IF end_offset NOT BETWEEN -840 AND 840
            OR end_at <> (end_local AT TIME ZONE 'UTC')-make_interval(mins => end_offset)
            OR (end_at AT TIME ZONE ZONE) <> end_local
            OR end_at <= start_at THEN
            RETURN FALSE;
        END IF;
    END IF;
    RETURN TRUE;
EXCEPTION
    WHEN OTHERS THEN
        RETURN FALSE;
    END;
END
$_$;

CREATE FUNCTION app_internal.calendar_matches_segment(p_event UUID, p_day DATE)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE((
        SELECT app_internal.calendar_pattern_matches(
        CASE WHEN d.scope = 'entire_series' THEN e.start_date ELSE d.original_date END,
        d.changes->'pattern', p_day)
        FROM couple_calendar.event_occurrence_edits d
        JOIN couple_calendar.events e ON e.id = d.series_event_id
        WHERE d.series_event_id = p_event AND d.changes ? 'pattern'
        AND (d.scope = 'entire_series' OR d.original_date <= p_day)
        ORDER BY d.created_at DESC, d.command_id DESC LIMIT 1
    ), TRUE)
$$;
