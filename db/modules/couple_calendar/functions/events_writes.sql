-- Couple Calendar / Events Writes

CREATE FUNCTION app_internal.apply_calendar_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    recovery couple_calendar.event_trash_recoveries%ROWTYPE;
    e couple_calendar.events%ROWTYPE;
    next_version BIGINT;
    command UUID := gen_random_uuid();
BEGIN
    IF OLD.source_module <> 'M05' OR OLD.source_type <> 'event' OR OLD.state = NEW.state THEN
        RETURN NEW;
    END IF;
    IF OLD.state = 'trashed' AND NEW.state = 'purged' THEN
        -- M10 has already verified the actor for manual purge or the expiry boundary for batch purge.
        -- The Event Resource remains soft-deleted; source records are independent and never cascaded.
        RETURN NEW;
    END IF;
    IF OLD.state <> 'trashed' OR NEW.state <> 'restored' THEN
        RAISE EXCEPTION 'invalid calendar Event Trash transition' USING ERRCODE = '23505';
    END IF;
    IF OLD.expires_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'calendar Event restore expired' USING ERRCODE = '23505';
    END IF;
    SELECT * INTO recovery FROM couple_calendar.event_trash_recoveries r
    WHERE r.trash_item_id = OLD.id AND r.event_id = OLD.source_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'calendar restore unavailable' USING ERRCODE = '23505';
    END IF;
    SELECT ev.* INTO e FROM couple_calendar.events ev
    JOIN account_platform.resources r ON r.id = ev.id
    WHERE ev.id = OLD.source_id AND ev.owner_id = OLD.owner_id AND r.owner_id = OLD.owner_id
        AND r.module = 'M05' AND r.kind = 'event' AND r.deleted_at IS NOT NULL FOR UPDATE OF ev, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'calendar Event unavailable' USING ERRCODE = '23505';
    END IF;
    UPDATE account_platform.resources SET deleted_at = NULL, version = version+1
        WHERE id = OLD.source_id;
    PERFORM set_config('app.calendar_actor_id', OLD.owner_id::TEXT, TRUE);
    PERFORM set_config('app.calendar_history_suppress', 'on', TRUE);
    UPDATE couple_calendar.events SET version = version+1, updated_at = clock_timestamp()
    WHERE id = OLD.source_id RETURNING version INTO next_version;
    INSERT INTO couple_calendar.event_revisions(event_id, revision, actor_id, action, snapshot)
    VALUES (OLD.source_id, next_version, OLD.owner_id, 'restored', jsonb_build_object(
        'title', e.title, 'category', e.category, 'description', e.description, 'status', e.status,
        'isAllDay', e.is_all_day, 'startDate', e.start_date, 'endDate', e.end_date,
        'timeZone', e.time_zone, 'startLocal', e.start_local, 'startAt', e.start_at,
        'endLocal', e.end_local, 'endAt', e.end_at));
    UPDATE couple_calendar.event_reminder_configs c SET
    enabled = (e.status IN ('tentative', 'confirmed') AND c.ends_at > clock_timestamp()
        AND c.starts_at-make_interval(mins => c.offset_minutes) > clock_timestamp()
        AND (c.grant_id IS NULL OR EXISTS (SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.id = c.grant_id AND g.resource_id = OLD.source_id AND g.revoked_at IS NULL
        AND s.state = 'active'))),
        state = CASE WHEN e.status NOT IN ('tentative', 'confirmed') THEN 'cancelled'
    WHEN c.ends_at <= clock_timestamp() OR c.starts_at-make_interval(mins => c.offset_minutes) <=
        clock_timestamp()
    THEN 'skipped'
    WHEN c.grant_id IS NOT NULL AND NOT EXISTS (SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.id = c.grant_id AND g.resource_id = OLD.source_id AND g.revoked_at IS NULL
        AND s.state = 'active')
    THEN 'cancelled'
    ELSE 'scheduled' END
    FROM unnest(recovery.reminder_ids) item(id)
    WHERE c.id = item.id AND c.event_id = OLD.source_id AND c.processed_at IS NULL;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (OLD.owner_id, command, 'M05', 'calendar.event.restore',
        encode(sha256(convert_to(jsonb_build_array(OLD.id, 'restored')::TEXT, 'UTF8')), 'hex'), OLD.source_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), OLD.owner_id, command, 'M05', 'calendar.event.restore', OLD.source_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), OLD.owner_id, command, 'M05', OLD.source_id, next_version,
        'calendar.event.restored');
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.calendar_edit_recipient_timezone(p_recipient UUID)
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE((SELECT pref.timezone FROM account_platform.personal_preferences pref
        WHERE pref.user_id = p_recipient), 'Asia/Ho_Chi_Minh')
$$;

CREATE FUNCTION app_internal.calendar_event_attributes(p_hash TEXT, p_event UUID)
RETURNS TABLE(location TEXT, shared BOOLEAN)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.location, e.owner_id <> app_internal.session_actor(p_hash)
        OR EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = e.id AND g.revoked_at IS NULL AND g.grantee_id <> e.owner_id
    )
    FROM couple_calendar.events e
    WHERE e.id = p_event AND app_internal.can_read_resource(p_hash, e.id)
$$;

CREATE FUNCTION app_internal.calendar_event_history(p_hash TEXT, p_event UUID)
RETURNS TABLE(
    kind TEXT,
    revision BIGINT,
    actor_role TEXT,
    action TEXT,
    occurred_at TIMESTAMP WITH TIME ZONE,
    changed_fields TEXT[],
    scope TEXT,
    occurrence_date DATE
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    owner_id UUID;
BEGIN
    SELECT e.owner_id INTO owner_id FROM couple_calendar.events e
    WHERE e.id = p_event AND app_internal.can_read_resource(p_hash, e.id);
    IF actor IS NULL OR owner_id IS NULL THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    WITH normalized AS (
        SELECT v.*,
        CASE WHEN v.snapshot ? 'location' THEN v.snapshot
        ELSE v.snapshot || jsonb_build_object('location', COALESCE(previous.location_value, 'null'::JSONB))
        END AS current_snapshot
        FROM couple_calendar.event_revisions v
        LEFT JOIN LATERAL (
        SELECT prior.snapshot->'location' AS location_value
        FROM couple_calendar.event_revisions prior
        WHERE prior.event_id = v.event_id AND prior.revision < v.revision
        AND prior.snapshot ? 'location'
        ORDER BY prior.revision DESC LIMIT 1
    ) previous ON TRUE
        WHERE v.event_id = p_event
    ), versions AS (
        SELECT v.*, lag(v.current_snapshot) OVER (ORDER BY v.revision) AS previous
        FROM normalized v
    ), feed AS (
        SELECT 'event'::TEXT AS kind, v.revision, v.actor_id, v.action, v.occurred_at,
        ARRAY(
        SELECT field FROM unnest(ARRAY['title', 'description', 'category', 'location', 'status',
        'isAllDay', 'startDate', 'endDate', 'timeZone', 'startLocal', 'endLocal', 'startAt', 'endAt'])
        field
        WHERE v.action = 'updated' AND v.previous IS NOT NULL
        AND v.current_snapshot->field IS DISTINCT FROM v.previous->field
    ) AS changed_fields, NULL::TEXT AS scope, NULL::DATE AS occurrence_date
        FROM versions v
        UNION ALL
        SELECT 'event'::TEXT, NULL::BIGINT, a.actor_id, 'created'::TEXT, c.committed_at, ARRAY[]::TEXT
        [],
        NULL::TEXT, NULL::DATE
        FROM app_internal.audit_events a
        JOIN app_internal.command_receipts c ON c.actor_id = a.actor_id
        AND c.command_id = a.command_id
        WHERE a.resource_id = p_event AND a.module = 'M05' AND a.action = 'calendar.event.register'
        AND NOT EXISTS (
        SELECT FROM couple_calendar.event_revisions v
        WHERE v.event_id = p_event AND v.action = 'created'
    )
        UNION ALL
        SELECT CASE WHEN a.module = 'M10' THEN 'permission'
        WHEN a.action LIKE 'calendar.source.%' THEN 'source'
        WHEN a.action LIKE 'calendar.event.%' THEN 'series' ELSE 'attendance' END,
        o.source_revision, a.actor_id,
        CASE WHEN h.cancelled THEN 'calendar.series.cancelled'
        WHEN h.cancelled = FALSE THEN 'calendar.series.moved' ELSE a.action END,
        a.recorded_at, ARRAY[]::TEXT[],
        COALESCE(h.scope, edit.scope, link.scope), COALESCE(h.original_date, edit.original_date,
        link.occurrence_key)
        FROM app_internal.audit_events a
        JOIN app_internal.command_receipts c ON c.actor_id = a.actor_id
        AND c.command_id = a.command_id
        LEFT JOIN app_internal.outbox o ON o.actor_id = a.actor_id
        AND o.command_id = a.command_id
        AND o.source_module = a.module
        LEFT JOIN couple_calendar.occurrence_history h ON h.actor_id = a.actor_id
        AND h.command_id = a.command_id
        LEFT JOIN couple_calendar.event_occurrence_edits edit ON edit.series_event_id = p_event
        AND edit.created_by = a.actor_id AND edit.command_id = a.command_id
        LEFT JOIN couple_calendar.event_source_links link ON link.id = c.result_ref
        AND link.event_id = p_event
        WHERE a.resource_id = p_event AND a.module IN ('M05', 'M10')
        AND (
        (a.module = 'M10' AND a.action IN ('permission.grant', 'permission.revoke'))
        OR (a.module = 'M05' AND a.action IN ('calendar.participant.invited',
        'calendar.attendance.responded',
        'calendar.event.exception', 'calendar.event.occurrence_edit',
        'calendar.event.occurrence_scope'))
        OR (a.module = 'M05' AND a.action IN ('calendar.source.link', 'calendar.source.unlink',
        'calendar.source.schedule.applied', 'calendar.source.schedule.conflict',
        'calendar.source.schedule.kept', 'calendar.source.schedule.confirmed',
        'calendar.source.schedule.pending')
        AND link.source_module IN ('M03', 'M04')
        AND app_internal.can_read_resource(p_hash, link.source_resource_id))
    )
    )
    SELECT f.kind, f.revision, CASE WHEN f.actor_id = actor THEN 'self'
        WHEN f.actor_id = owner_id THEN 'owner'
    ELSE 'partner' END, f.action, f.occurred_at, f.changed_fields, f.scope, f.occurrence_date
    FROM feed f ORDER BY f.occurred_at DESC, f.kind, f.revision DESC;
END
$$;

CREATE FUNCTION app_internal.calendar_root_matches(a DATE, r JSONB, d DATE)
RETURNS BOOLEAN
LANGUAGE plpgsql IMMUTABLE STRICT
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    unit_name TEXT := CASE r->>'frequency' WHEN 'custom' THEN r->>'unit'
    WHEN 'daily' THEN 'day' WHEN 'weekly' THEN 'week' WHEN 'monthly' THEN 'month'
        ELSE 'year' END;
    stride INTEGER := (r->>'interval')::INTEGER;
    remaining INTEGER := (r->>'count')::INTEGER;
    first_dow INTEGER := extract(dow FROM a);
    target_dow INTEGER := extract(dow FROM d);
    weekday INTEGER := (r->'weekdays'->>0)::INTEGER;
    nth INTEGER := (r->>'weekOfMonth')::INTEGER;
    distance INTEGER;
    ordinal INTEGER;
    first_day DATE;
    last_day DATE;
    candidate DATE;
BEGIN
    IF d < a OR d > (r->>'endDate')::DATE THEN
        RETURN FALSE;
    END IF;
    IF unit_name = 'day' THEN
        RETURN (d-a)%stride = 0 AND (remaining IS NULL OR (d-a)/stride < remaining);
    ELSIF unit_name = 'week' THEN
        distance := (d-a+first_dow)/7;
        IF distance%stride <> 0 THEN
            RETURN FALSE;
        END IF;
        SELECT CASE WHEN bool_or(n = target_dow) THEN count(*)*(distance/stride)
        + count(*) FILTER(WHERE n <= target_dow) - count(*) FILTER(
            WHERE n < first_dow) END
        INTO ordinal FROM (SELECT DISTINCT value::INTEGER AS n FROM
            jsonb_array_elements_text(COALESCE(r->'weekdays', jsonb_build_array(first_dow)))) days;
        RETURN ordinal IS NOT NULL AND (remaining IS NULL OR ordinal <= remaining);
    END IF;
    IF unit_name = 'year' THEN
        stride := stride*12;
    END IF;
    distance := (extract(year FROM d)-extract(year FROM a))*12+extract(month
        FROM d)-extract(month FROM a);
    IF distance%stride <> 0 THEN
        RETURN FALSE;
    END IF;
    -- Only finite rules need earlier months to count missing fifth weekdays.
    FOR i IN (CASE WHEN remaining IS NULL THEN distance ELSE 0 END)..distance BY stride LOOP
        first_day := date_trunc('month', a::TIMESTAMP)+make_interval(months => i);
        last_day := first_day+INTERVAL '1 month - 1 day';
        IF nth = -1 THEN
            candidate := last_day-(extract(dow FROM last_day)::INTEGER-weekday+7)%7;
        ELSIF nth IS NOT NULL THEN
            candidate := first_day+(weekday-extract(dow FROM first_day)::INTEGER+7)%7+7*(nth-1);
        ELSE
            candidate := LEAST(last_day, first_day+(COALESCE((r->>'dayOfMonth')::INTEGER, extract(
                day FROM a)::INTEGER)-1));
        END IF;
        IF candidate < a OR candidate > last_day THEN
            CONTINUE;
        END IF;
        IF candidate = d THEN
            RETURN TRUE;
        END IF;
        remaining := remaining-1;
        IF remaining = 0 THEN
            RETURN FALSE;
        END IF;
    END LOOP;
    RETURN FALSE;
END
$$;

CREATE FUNCTION app_internal.calendar_search_context(
    p_hash TEXT,
    p_ids UUID[],
    p_from DATE,
    p_through DATE
)
RETURNS TABLE(
    id UUID,
    is_owner BOOLEAN,
    shared BOOLEAN,
    attendees JSONB,
    links JSONB,
    reminder_dates DATE[],
    recurrence_rule JSONB,
    series_start DATE,
    exceptions JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH readable AS MATERIALIZED (
        SELECT r.id, r.owner_id, r.kind, app_internal.session_actor(p_hash) AS actor
        FROM account_platform.resources r
        WHERE r.id = ANY(p_ids) AND r.module = 'M05' AND r.kind IN ('event', 'anniversary')
        AND r.deleted_at IS NULL AND app_internal.can_read_resource(p_hash, r.id)
        AND p_through BETWEEN p_from AND p_from+366
    )
    SELECT r.id, r.owner_id = r.actor,
        r.owner_id <> r.actor OR EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL AND g.grantee_id <> r.actor
    ),
        COALESCE(d.attendees, '[]'::JSONB),
        COALESCE((SELECT jsonb_agg(to_jsonb(link) ORDER BY link.link_id)
        FROM app_internal.list_calendar_event_sources(p_hash, r.id) link
        WHERE link.scope <> 'occurrence' OR (link.occurrence_key BETWEEN bounds.earliest
        AND p_through
        OR EXISTS (SELECT FROM couple_calendar.event_occurrence_exceptions moved
        WHERE moved.series_event_id = r.id AND moved.original_date = link.occurrence_key
        AND moved.override_start_date BETWEEN bounds.earliest AND p_through))
    ), '[]'::JSONB),
        ARRAY(SELECT DISTINCT c.occurrence_date
        FROM couple_calendar.event_reminder_configs c
        LEFT JOIN account_platform.resource_grants g ON g.id = c.grant_id
        WHERE c.event_id = r.id AND c.recipient_id = r.actor AND c.enabled
        AND c.state NOT IN ('cancelled', 'skipped')
        AND (c.grant_id IS NULL OR (g.id IS NOT NULL AND g.revoked_at IS NULL))
        AND (c.occurrence_date BETWEEN bounds.earliest AND p_through
        OR EXISTS (SELECT FROM couple_calendar.event_occurrence_exceptions moved
        WHERE moved.series_event_id = r.id AND moved.original_date = c.occurrence_date
        AND moved.override_start_date BETWEEN bounds.earliest AND p_through))
        ORDER BY c.occurrence_date),
        s.recurrence_rule, CASE WHEN s.event_id IS NOT NULL THEN d.start_date END,
        COALESCE((SELECT jsonb_object_agg(x.original_date::TEXT,
        jsonb_build_object('cancelled', x.is_cancelled, 'startDate', COALESCE(x.override_start_date,
        x.original_date)))
        FROM couple_calendar.event_occurrence_exceptions x
        WHERE x.series_event_id = s.event_id AND (x.original_date BETWEEN bounds.earliest
        AND p_through
        OR x.override_start_date BETWEEN bounds.earliest AND p_through)
    ), '{}'::JSONB)
    FROM readable r
    LEFT JOIN LATERAL app_internal.read_calendar_event_detail(p_hash, r.id) d ON r.kind = 'event'
    LEFT JOIN couple_calendar.event_series s ON s.event_id = r.id
    CROSS JOIN LATERAL (
        SELECT p_from-(COALESCE(d.end_date, d.end_local::DATE, d.start_date)-d.start_date) AS
        earliest
    ) bounds
    WHERE r.kind = 'anniversary' OR d.id IS NOT NULL
$$;

CREATE FUNCTION app_internal.cancel_calendar_event(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_expected_version BIGINT,
    p_scope TEXT,
    p_confirmed BOOLEAN
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    e couple_calendar.events%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    PERFORM app_internal.lock_calendar_write($1, $3);
    IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_expected_version IS NULL
        OR p_expected_version < 1
        OR p_scope IS DISTINCT FROM 'event' OR p_confirmed IS DISTINCT
        FROM TRUE THEN
        RAISE EXCEPTION 'invalid calendar cancellation' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash, p_event)
        OR NOT (
        e.owner_id = actor OR EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = p_event AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL)
    ) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_event, p_expected_version, p_scope,
        p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.event.cancel'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN e.version;
    END IF;
    IF e.version <> p_expected_version OR e.status IN ('cancelled', 'completed') THEN
        RAISE EXCEPTION 'calendar version conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id = p_event) THEN
        RAISE EXCEPTION 'explicit recurrence scope required' USING ERRCODE = '22023';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.event.cancel', fingerprint, p_event);
    PERFORM set_config('app.calendar_actor_id', actor::TEXT, TRUE);
    UPDATE couple_calendar.events SET status = 'cancelled', version = version+1, updated_at =
        clock_timestamp()
    WHERE id = p_event RETURNING version INTO e.version;
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.event.cancel', p_event);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', p_event, e.version,
        'calendar.event.cancelled');
    RETURN e.version;
END;
$_$;

CREATE FUNCTION app_internal.edit_calendar_event(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_expected_version BIGINT,
    p_title TEXT,
    p_category TEXT,
    p_description TEXT,
    p_is_all_day BOOLEAN,
    p_start_date DATE,
    p_end_date DATE,
    p_time_zone TEXT,
    p_start_local TIMESTAMP WITHOUT TIME ZONE,
    p_start_at TIMESTAMP WITH TIME ZONE,
    p_start_offset_minutes SMALLINT,
    p_end_local TIMESTAMP WITHOUT TIME ZONE,
    p_end_at TIMESTAMP WITH TIME ZONE,
    p_end_offset_minutes SMALLINT
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    e couple_calendar.events%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    reminder_ids UUID[];
    next_version BIGINT;
BEGIN
    PERFORM app_internal.lock_calendar_write($1, $3);
    IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_expected_version < 1
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 160
        OR p_category NOT IN ('couple_date', 'anniversary', 'birthday', 'trip', 'personal',
        'appointment', 'custom')
        OR p_is_all_day IS NULL OR p_start_date IS NULL
        OR (p_description IS NOT NULL AND length(p_description) > 4000) THEN
        RAISE EXCEPTION 'invalid calendar edit' USING ERRCODE = '22023';
    END IF;
    IF p_is_all_day THEN
        IF (p_end_date IS NOT NULL AND p_end_date < p_start_date) OR p_time_zone IS NOT NULL
            OR p_start_local IS NOT NULL OR p_start_at IS NOT NULL
            OR p_start_offset_minutes IS NOT NULL
            OR p_end_local IS NOT NULL OR p_end_at IS NOT NULL OR p_end_offset_minutes IS NOT NULL
            THEN
            RAISE EXCEPTION 'invalid all-day timing' USING ERRCODE = '22023';
        END IF;
    ELSIF p_end_date IS NOT NULL OR p_time_zone IS NULL
        OR NOT EXISTS (SELECT FROM pg_timezone_names WHERE name = p_time_zone)
        OR p_start_local IS NULL OR p_start_at IS NULL OR p_start_offset_minutes NOT BETWEEN -840
        AND 840
        OR (p_end_local IS NULL) <> (p_end_at IS NULL)
        OR (p_end_local IS NULL) <> (p_end_offset_minutes IS NULL)
        OR p_start_date <> p_start_local::DATE
        OR p_start_at <> (p_start_local AT TIME ZONE 'UTC')-make_interval(mins =>
        p_start_offset_minutes)
        OR (p_end_local IS NOT NULL AND (p_end_offset_minutes NOT BETWEEN -840
        AND 840
        OR p_end_at <> (p_end_local AT TIME ZONE 'UTC')-make_interval(mins => p_end_offset_minutes)))
        OR (p_end_at IS NOT NULL AND p_end_at <= p_start_at) THEN
        RAISE EXCEPTION 'invalid timed event' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_event, p_expected_version, btrim(p_title), p_category, p_description, p_is_all_day,
        p_start_date, p_end_date,
        p_time_zone, p_start_local, p_start_at, p_start_offset_minutes, p_end_local, p_end_at,
        p_end_offset_minutes
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash, p_event)
        OR NOT (
        e.owner_id = actor OR EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = p_event AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL)
    ) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.event.edit'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar edit command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN p_expected_version+1;
    END IF;
    IF e.version <> p_expected_version THEN
        RAISE EXCEPTION 'calendar version conflict' USING ERRCODE = '40001';
    END IF;
    IF e.status IN ('cancelled', 'completed') OR EXISTS (
        SELECT FROM couple_calendar.event_series s WHERE s.event_id = p_event
    ) THEN
        RAISE EXCEPTION 'calendar edit scope unavailable' USING ERRCODE = '22023';
    END IF;

    SELECT COALESCE(array_agg(c.id), '{}'::UUID[]) INTO reminder_ids
    FROM couple_calendar.event_reminder_configs c
    WHERE c.event_id = p_event AND c.enabled AND c.processed_at IS NULL;

    PERFORM set_config('app.calendar_actor_id', actor::TEXT, TRUE);
    UPDATE couple_calendar.events SET
    title = btrim(p_title), category = p_category, description = p_description,
        is_all_day = p_is_all_day, start_date = p_start_date, end_date = p_end_date, time_zone =
        p_time_zone,
        start_local = p_start_local, start_at = p_start_at, start_offset_minutes =
        p_start_offset_minutes,
        end_local = p_end_local, end_at = p_end_at, end_offset_minutes = p_end_offset_minutes,
        version = version+1, updated_at = clock_timestamp()
    WHERE id = p_event RETURNING version INTO next_version;

    UPDATE couple_calendar.event_reminder_configs c SET
    occurrence_date = p_start_date,
        starts_at = CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN c.starts_at
    WHEN p_is_all_day THEN p_start_date::TIMESTAMP AT TIME ZONE app_internal.calendar_edit_recipient_timezone
        (c.recipient_id) ELSE p_start_at END,
        ends_at = CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN c.ends_at
    WHEN p_is_all_day THEN (COALESCE(p_end_date, p_start_date)+1)::TIMESTAMP AT TIME ZONE
        app_internal.calendar_edit_recipient_timezone(c.recipient_id)
        ELSE p_end_at END,
        enabled = CASE WHEN p_is_all_day
    THEN (COALESCE(p_end_date, p_start_date)+1)::TIMESTAMP AT TIME ZONE app_internal.calendar_edit_recipient_timezone
        (c.recipient_id) > clock_timestamp()
    ELSE p_end_at IS NOT NULL AND p_end_at > clock_timestamp() END,
        state = CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN 'cancelled'
    WHEN (CASE WHEN p_is_all_day THEN (COALESCE(p_end_date, p_start_date)+1)::TIMESTAMP AT TIME ZONE
        app_internal.calendar_edit_recipient_timezone(c.recipient_id)
        ELSE p_end_at END) > clock_timestamp() THEN 'scheduled' ELSE 'skipped' END
    FROM unnest(reminder_ids) reminder(id)

    WHERE c.id = reminder.id AND c.processed_at IS NULL;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.event.edit', fingerprint, p_event);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.event.edit', p_event);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', p_event, next_version,
        'calendar.event.edited');
    RETURN next_version;
END;
$_$;

CREATE FUNCTION app_internal.edit_calendar_event(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_expected_version BIGINT,
    p_title TEXT,
    p_category TEXT,
    p_description TEXT,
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
    p_details JSONB
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    e couple_calendar.events%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    reminder_ids UUID[];
    next_version BIGINT;
    base JSONB;
    original JSONB;
    incoming JSONB;
    current_values JSONB;
    field TEXT;
BEGIN
    PERFORM app_internal.lock_calendar_write($1, $3);
    IF p_details IS NULL OR jsonb_typeof(p_details) <> 'object'
        OR (p_details-'location'-'status') <> '{}'::JSONB
        OR (p_details ? 'status' AND COALESCE(p_details->>'status', '') NOT IN ('tentative',
        'confirmed', 'completed'))
        OR (p_details ? 'location' AND jsonb_typeof(p_details->'location') NOT IN ('null', 'string'))
        OR length(p_details->>'location') > 300 OR p_category IS NULL
        OR p_expected_version IS NULL
        OR actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_expected_version < 1
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 160
        OR p_category NOT IN ('couple_date', 'anniversary', 'birthday', 'trip', 'personal',
        'appointment', 'custom')
        OR p_is_all_day IS NULL OR p_start_date IS NULL
        OR (p_description IS NOT NULL AND length(p_description) > 4000) THEN
        RAISE EXCEPTION 'invalid calendar edit' USING ERRCODE = '22023';
    END IF;
    IF p_is_all_day THEN
        IF (p_end_date IS NOT NULL AND p_end_date < p_start_date) OR p_time_zone IS NOT NULL
            OR p_start_local IS NOT NULL OR p_start_at IS NOT NULL
            OR p_start_offset_minutes IS NOT NULL
            OR p_end_local IS NOT NULL OR p_end_at IS NOT NULL OR p_end_offset_minutes IS NOT NULL
            THEN
            RAISE EXCEPTION 'invalid all-day timing' USING ERRCODE = '22023';
        END IF;
    ELSIF p_end_date IS NOT NULL OR p_time_zone IS NULL
        OR NOT EXISTS (SELECT FROM pg_timezone_names WHERE name = p_time_zone)
        OR p_start_local IS NULL OR p_start_at IS NULL OR p_start_offset_minutes NOT BETWEEN -840
        AND 840
        OR (p_end_local IS NULL) <> (p_end_at IS NULL)
        OR (p_end_local IS NULL) <> (p_end_offset_minutes IS NULL)
        OR p_start_date <> p_start_local::DATE
        OR p_start_at <> (p_start_local AT TIME ZONE 'UTC')-make_interval(mins =>
        p_start_offset_minutes)
        OR (p_end_local IS NOT NULL AND (p_end_offset_minutes NOT BETWEEN -840
        AND 840
        OR p_end_at <> (p_end_local AT TIME ZONE 'UTC')-make_interval(mins => p_end_offset_minutes)))
        OR (p_end_at IS NOT NULL AND p_end_at <= p_start_at) THEN
        RAISE EXCEPTION 'invalid timed event' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_details, p_event, p_expected_version, btrim(p_title), p_category, p_description,
        p_is_all_day, p_start_date, p_end_date,
        p_time_zone, p_start_local, p_start_at, p_start_offset_minutes, p_end_local, p_end_at,
        p_end_offset_minutes
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash, p_event)
        OR NOT (
        e.owner_id = actor OR EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = p_event AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL)
    ) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    IF p_details->>'status' = 'completed' AND e.owner_id <> actor THEN
        RAISE EXCEPTION 'owner confirmation required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.event.edit'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar edit command conflict' USING ERRCODE = '40001';
        END IF;
        -- A merged edit may commit several versions beyond the form's base.
        SELECT source_revision INTO STRICT next_version FROM app_internal.outbox
        WHERE actor_id = actor AND command_id = p_command AND source_module = 'M05'
            AND source_id = p_event AND event_type = 'calendar.event.edited';
        RETURN next_version;
    END IF;

    IF e.version <> p_expected_version THEN
        -- Compare the submitted form with its immutable base under the Event row lock.
        -- Never rebase across Trash/restore, a terminal status or incomplete history.
        SELECT snapshot INTO base FROM couple_calendar.event_revisions
        WHERE event_id = p_event AND revision = p_expected_version;
        -- The original Trash and restore snapshots omit location. Neither transition
        -- modifies it. Resolve it at the draft revision, never from a later edit.
        IF base IS NOT NULL AND NOT (base ? 'location') THEN
            base := base || jsonb_build_object('location', (
                SELECT snapshot->'location' FROM couple_calendar.event_revisions
                WHERE event_id = p_event AND revision < p_expected_version
                AND snapshot ? 'location'
                ORDER BY revision DESC LIMIT 1
            ));
        END IF;
        IF p_expected_version > e.version OR base IS NULL
            OR p_details->>'status' = 'completed' OR e.status IN ('cancelled', 'completed')
            OR EXISTS (SELECT FROM couple_calendar.event_revisions
            WHERE event_id = p_event AND revision > p_expected_version
            AND action <> 'updated') THEN
            RAISE EXCEPTION 'calendar version conflict' USING ERRCODE = '40001';
        END IF;

        -- Date, wall time, zone and instant form a single value, including DST folds.
        original := jsonb_build_object('title', base->'title', 'category', base->'category',
            'description', base->'description', 'location', base->'location', 'status', base->
            'status',
            'timing', jsonb_build_array(base->'isAllDay', base->'startDate', base->'endDate', base->
            'timeZone',
            (base->>'startLocal')::TIMESTAMP, (base->>'startAt')::TIMESTAMPTZ,
            (base->>'endLocal')::TIMESTAMP, (base->>'endAt')::TIMESTAMPTZ));
        incoming := jsonb_build_object('title', btrim(p_title), 'category', p_category,
            'description', p_description, 'location', CASE WHEN p_details ? 'location'
            THEN NULLIF(btrim(p_details->>'location'), '') ELSE base->>'location' END,
            'status', COALESCE(p_details->>'status', base->>'status'),
            'timing', jsonb_build_array(p_is_all_day, p_start_date, p_end_date, p_time_zone,
            p_start_local, p_start_at, p_end_local, p_end_at));
        current_values := jsonb_build_object('title', e.title, 'category', e.category,
            'description', e.description, 'location', e.location, 'status', e.status,
            'timing', jsonb_build_array(e.is_all_day, e.start_date, e.end_date, e.time_zone,
            e.start_local, e.start_at, e.end_local, e.end_at));

        FOR field IN SELECT jsonb_object_keys(original) LOOP
            IF incoming->field = original->field THEN
                incoming := jsonb_set(incoming, ARRAY[field], current_values->field);
            ELSIF current_values->field <> original->field THEN
                RAISE EXCEPTION 'calendar version conflict' USING ERRCODE = '40001';
            END IF;
        END LOOP;
        p_title := incoming->>'title';
        p_category := incoming->>'category';
        p_description := incoming->>'description';
        p_details := jsonb_build_object('location', incoming->'location', 'status', incoming->
            'status');
        IF original->'timing' <> current_values->'timing' THEN
            p_is_all_day := e.is_all_day;
            p_start_date := e.start_date;
            p_end_date := e.end_date;
            p_time_zone := e.time_zone;
            p_start_local := e.start_local;
            p_start_at := e.start_at;
            p_start_offset_minutes := e.start_offset_minutes;
            p_end_local := e.end_local;
            p_end_at := e.end_at;
            p_end_offset_minutes := e.end_offset_minutes;
        END IF;
    END IF;
    IF e.status IN ('cancelled', 'completed') OR EXISTS (
        SELECT FROM couple_calendar.event_series s WHERE s.event_id = p_event
    ) THEN
        RAISE EXCEPTION 'calendar edit scope unavailable' USING ERRCODE = '22023';
    END IF;

    SELECT COALESCE(array_agg(c.id), '{}'::UUID[]) INTO reminder_ids
    FROM couple_calendar.event_reminder_configs c
    WHERE c.event_id = p_event AND c.enabled AND c.processed_at IS NULL;

    PERFORM set_config('app.calendar_actor_id', actor::TEXT, TRUE);
    UPDATE couple_calendar.events SET
    title = btrim(p_title), category = p_category, description = p_description,
        location = CASE WHEN p_details ? 'location' THEN NULLIF(btrim(p_details->>'location'), '')
        ELSE e.location END,
        status = COALESCE(p_details->>'status', e.status),
        is_all_day = p_is_all_day, start_date = p_start_date, end_date = p_end_date, time_zone =
        p_time_zone,
        start_local = p_start_local, start_at = p_start_at, start_offset_minutes =
        p_start_offset_minutes,
        end_local = p_end_local, end_at = p_end_at, end_offset_minutes = p_end_offset_minutes,
        version = version+1, updated_at = clock_timestamp()
    WHERE id = p_event RETURNING version INTO next_version;

    -- Reuse a destination row when present. The event trigger has disabled the
    -- old schedule. The existing processed_at guard prevents a second delivery.
    SELECT COALESCE(array_agg(COALESCE(dest.id, src.id)), '{}'::UUID[]) INTO reminder_ids
    FROM couple_calendar.event_reminder_configs src
    LEFT JOIN couple_calendar.event_reminder_configs dest ON dest.event_id = src.event_id
        AND dest.recipient_id = src.recipient_id AND dest.offset_minutes = src.offset_minutes
        AND dest.occurrence_date = p_start_date
    WHERE src.id = ANY(reminder_ids) AND src.processed_at IS NULL;

    UPDATE couple_calendar.event_reminder_configs c SET
    occurrence_date = p_start_date,
        starts_at = CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN c.starts_at
    WHEN p_is_all_day THEN p_start_date::TIMESTAMP AT TIME ZONE app_internal.calendar_edit_recipient_timezone
        (c.recipient_id) ELSE p_start_at END,
        ends_at = CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN c.ends_at
    WHEN p_is_all_day THEN (COALESCE(p_end_date, p_start_date)+1)::TIMESTAMP AT TIME ZONE
        app_internal.calendar_edit_recipient_timezone(c.recipient_id)
        ELSE p_end_at END,
        enabled = CASE WHEN p_is_all_day
    THEN (COALESCE(p_end_date, p_start_date)+1)::TIMESTAMP AT TIME ZONE app_internal.calendar_edit_recipient_timezone
        (c.recipient_id) > clock_timestamp()
    ELSE p_end_at IS NOT NULL AND p_end_at > clock_timestamp() END,
        state = CASE WHEN NOT p_is_all_day AND p_end_at IS NULL THEN 'cancelled'
    WHEN (CASE WHEN p_is_all_day THEN (COALESCE(p_end_date, p_start_date)+1)::TIMESTAMP AT TIME ZONE
        app_internal.calendar_edit_recipient_timezone(c.recipient_id)
        ELSE p_end_at END) > clock_timestamp() THEN 'scheduled' ELSE 'skipped' END
    FROM unnest(reminder_ids) reminder(id)
    WHERE c.id = reminder.id AND c.processed_at IS NULL AND (p_details->>'status') IS DISTINCT
        FROM 'completed';

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.event.edit', fingerprint, p_event);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.event.edit', p_event);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', p_event, next_version,
        'calendar.event.edited');
    RETURN next_version;
END;
$_$;

CREATE FUNCTION app_internal.invite_calendar_participant(
    p_session_hash TEXT,
    p_event UUID,
    p_participant UUID,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    invitation_grant UUID;
    shared_space UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
    END IF;
    IF p_event IS NULL OR p_participant IS NULL OR p_confirmed IS DISTINCT
        FROM TRUE THEN
        RAISE EXCEPTION 'explicit invitation required' USING ERRCODE = '22023';
    END IF;
    IF p_participant <> actor THEN
        SELECT g.id, g.space_id INTO invitation_grant, shared_space
        FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p_event AND g.granted_by = actor AND g.grantee_id = p_participant
            AND g.revoked_at IS NULL AND s.state = 'active' AND g.role IN ('viewer', 'commenter',
            'editor');
        IF NOT FOUND THEN
            RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
        END IF;
        PERFORM app_internal.lock_active_space_write(p_session_hash, shared_space);
    ELSE
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
        PERFORM 1 FROM account_platform.sessions WHERE token_hash = p_session_hash
            AND account_id = actor
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    PERFORM 1 FROM account_platform.resources r JOIN couple_calendar.events e ON e.id = r.id
    WHERE r.id = p_event AND r.owner_id = actor AND app_internal.can_read_resource(p_session_hash, r.id)
    FOR UPDATE OF r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
    END IF;
    IF invitation_grant IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resource_grants WHERE id = invitation_grant
            AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    INSERT INTO couple_calendar.event_attendance(event_id, participant_id, invited_by_account_id,
        grant_id)
    VALUES (p_event, p_participant, actor, invitation_grant)
    ON CONFLICT(event_id, participant_id) DO UPDATE SET
    grant_id = EXCLUDED.grant_id, invited_by_account_id = EXCLUDED.invited_by_account_id, invited_at
        = clock_timestamp(),
        response = 'no_response', responded_at = NULL, updated_at = clock_timestamp(),
        version = couple_calendar.event_attendance.version+1
    WHERE couple_calendar.event_attendance.grant_id IS DISTINCT FROM EXCLUDED.grant_id;
    RETURN p_participant;
END
$$;

CREATE FUNCTION app_internal.lock_calendar_write(
    p_hash TEXT,
    p_event UUID,
    p_source UUID DEFAULT NULL::UUID
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    space UUID;
BEGIN
    FOR space IN SELECT DISTINCT g.space_id FROM account_platform.resource_grants g
    WHERE g.resource_id IN (p_event, p_source) AND g.revoked_at IS NULL
        ORDER BY g.space_id
    LOOP
        PERFORM app_internal.lock_active_space_write(p_hash, space);
    END LOOP;
END
$$;

CREATE FUNCTION app_internal.on_calendar_event_purged()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM app_internal.release_purged_calendar_links(OLD.source_id, OLD.owner_id);
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.record_calendar_attendance_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    change_actor UUID;
    change_action TEXT;
    command UUID := gen_random_uuid();
BEGIN
    IF TG_OP = 'INSERT' OR NEW.grant_id IS DISTINCT FROM OLD.grant_id THEN
        change_actor := NEW.invited_by_account_id;
        change_action := 'calendar.participant.invited';
    ELSE
        change_actor := NEW.participant_id;
        change_action := 'calendar.attendance.responded';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (change_actor, command, 'M05', change_action,
        encode(sha256(convert_to(jsonb_build_array(NEW.event_id, NEW.participant_id,
        NEW.grant_id, NEW.response, NEW.version)::TEXT, 'UTF8')), 'hex'), NEW.event_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), change_actor, command, 'M05', change_action, NEW.event_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), change_actor, command, 'M05', NEW.id, NEW.version, change_action);
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.record_calendar_event_revision()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
BEGIN
    IF current_setting('app.calendar_history_suppress', TRUE) = 'on' THEN
        RETURN NEW;
    END IF;
    actor := COALESCE(NULLIF(current_setting('app.calendar_actor_id', TRUE), '')::UUID, NEW.owner_id);
    INSERT INTO couple_calendar.event_revisions(event_id, revision, actor_id, action, snapshot)
    VALUES (NEW.id, NEW.version, actor,
        CASE WHEN TG_OP = 'UPDATE' AND NEW.status = 'cancelled' AND OLD.status IS DISTINCT
        FROM 'cancelled' THEN 'cancelled'
        WHEN TG_OP = 'INSERT' THEN 'created' ELSE 'updated' END,
        jsonb_build_object('title', NEW.title, 'category', NEW.category, 'description', NEW.description,
        'location', NEW.location, 'status', NEW.status, 'isAllDay', NEW.is_all_day, 'startDate', NEW.start_date,
        'endDate', NEW.end_date,
        'timeZone', NEW.time_zone, 'startLocal', NEW.start_local, 'startAt', NEW.start_at,
        'endLocal', NEW.end_local, 'endAt', NEW.end_at));
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.register_calendar_event(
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
    p_end_offset_minutes SMALLINT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    event_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_category IS NULL
        OR p_is_all_day IS NULL OR p_start_date IS NULL THEN
        RAISE EXCEPTION 'invalid calendar event' USING ERRCODE = '22023';
    END IF;
    IF length(btrim(p_title)) = 0 OR p_category NOT IN (
        'couple_date', 'anniversary', 'birthday', 'trip', 'personal', 'appointment', 'custom'
    ) OR COALESCE(p_status, 'tentative') NOT IN ('tentative', 'confirmed', 'completed', 'cancelled')
        THEN
        RAISE EXCEPTION 'invalid calendar event fields' USING ERRCODE = '22023';
    END IF;
    IF p_is_all_day THEN
        IF p_end_date IS NOT NULL AND p_end_date < p_start_date OR p_time_zone IS NOT NULL
            OR p_start_local IS NOT NULL OR p_start_at IS NOT NULL
            OR p_start_offset_minutes IS NOT NULL
            OR p_end_local IS NOT NULL OR p_end_at IS NOT NULL OR p_end_offset_minutes IS NOT NULL
            THEN
            RAISE EXCEPTION 'invalid all-day timing' USING ERRCODE = '22023';
        END IF;
    ELSE
        IF p_end_date IS NOT NULL OR p_time_zone IS NULL OR length(p_time_zone) = 0
            OR p_start_local IS NULL OR p_start_at IS NULL OR p_start_offset_minutes IS NULL
            OR (p_end_local IS NULL) <> (p_end_at IS NULL)
            OR (p_end_local IS NULL) <> (p_end_offset_minutes IS NULL)
            OR p_start_date <> p_start_local::DATE
            OR p_start_at <> (p_start_local AT TIME ZONE 'UTC')-make_interval(mins =>
            p_start_offset_minutes)
            OR (p_end_local IS NOT NULL AND p_end_at <> (p_end_local AT TIME ZONE 'UTC')-
            make_interval(mins => p_end_offset_minutes))
            OR (p_end_at IS NOT NULL AND p_end_at <= p_start_at) THEN
            RAISE EXCEPTION 'invalid timed event' USING ERRCODE = '22023';
        END IF;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        btrim(p_title), p_category, p_description, COALESCE(p_status, 'tentative'), p_is_all_day,
        p_start_date, p_end_date, p_time_zone, p_start_local, p_start_at, p_start_offset_minutes,
        p_end_local, p_end_at, p_end_offset_minutes
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.event.register'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar event command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    event_id := gen_random_uuid();
    -- An M10 resource with no grant remains private by default.
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (event_id, 'M05', 'event', actor, 'standard');
    INSERT INTO couple_calendar.events(
        id, owner_id, title, category, description, status, is_all_day, start_date, end_date,
        time_zone,
        start_local, start_at, start_offset_minutes, end_local, end_at, end_offset_minutes
    ) VALUES (
        event_id, actor, btrim(p_title), p_category, p_description, COALESCE(p_status, 'tentative'),
        p_is_all_day,
        p_start_date, p_end_date, p_time_zone, p_start_local, p_start_at, p_start_offset_minutes,
        p_end_local, p_end_at, p_end_offset_minutes
    );
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.event.register', fingerprint, event_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.event.register', event_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', event_id, 1, 'calendar.event.registered');
    RETURN event_id;
END;
$$;

CREATE FUNCTION app_internal.set_calendar_event_attendance(
    p_session_hash TEXT,
    p_event UUID,
    p_response TEXT
)
RETURNS TEXT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    invitation couple_calendar.event_attendance%ROWTYPE;
    shared_space UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_event IS NULL OR p_response IS NULL OR p_response NOT IN (
        'going', 'maybe', 'not_going', 'no_response'
    ) THEN
        RAISE EXCEPTION 'invalid attendance response' USING ERRCODE = '22023';
    END IF;
    SELECT a.* INTO invitation FROM couple_calendar.event_attendance a
    WHERE a.event_id = p_event AND a.participant_id = actor;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'invitation required' USING ERRCODE = '42501';
    END IF;
    SELECT space_id INTO shared_space FROM account_platform.resource_grants
    WHERE resource_id = p_event AND revoked_at IS NULL
        AND (invitation.grant_id IS NULL OR id = invitation.grant_id)
    ORDER BY id LIMIT 1;
    IF shared_space IS NOT NULL THEN
        PERFORM app_internal.lock_active_space_write(p_session_hash, shared_space);
    ELSE
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
        PERFORM 1 FROM account_platform.sessions WHERE token_hash = p_session_hash
            AND account_id = actor AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR
            SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = p_event FOR UPDATE;
    IF invitation.grant_id IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resource_grants WHERE id = invitation.grant_id
            AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF NOT app_internal.can_read_resource(p_session_hash, p_event)
        OR NOT EXISTS (SELECT 1 FROM couple_calendar.events WHERE id = p_event) THEN
        RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
    END IF;
    UPDATE couple_calendar.event_attendance SET response = p_response,
        responded_at = CASE WHEN p_response = 'no_response' THEN NULL
        ELSE clock_timestamp() END,
        updated_at = clock_timestamp(), version = version+1
    WHERE event_id = p_event AND participant_id = actor
        AND grant_id IS NOT DISTINCT FROM invitation.grant_id AND response <> p_response;
    RETURN p_response;
END
$$;

CREATE FUNCTION app_internal.trash_calendar_event(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_expected_version BIGINT,
    p_scope TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_event IS NOT NULL THEN
        PERFORM app_internal.require_active_space_for_shared_resource(p_event, FALSE);
    END IF;
    RETURN app_internal.trash_calendar_event_0299(
        p_hash, p_command, p_event, p_expected_version, p_scope, p_confirmed
    );
END;
$$;

CREATE FUNCTION app_internal.trash_calendar_event_0299(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_expected_version BIGINT,
    p_scope TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    e couple_calendar.events%ROWTYPE;
    resource account_platform.resources%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    item UUID;
    fingerprint TEXT;
    reminders UUID[];
BEGIN
    PERFORM app_internal.lock_calendar_write($1, $3);
    IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_expected_version < 1
        OR p_scope NOT IN ('event', 'series') OR p_confirmed IS DISTINCT
        FROM TRUE THEN
        RAISE EXCEPTION 'invalid calendar trash request' USING ERRCODE = '22023';
    END IF;
    SELECT ev.* INTO e FROM couple_calendar.events ev
    JOIN account_platform.resources r ON r.id = ev.id
    WHERE ev.id = p_event FOR UPDATE OF ev, r;
    IF NOT FOUND OR e.owner_id <> actor THEN
        RAISE EXCEPTION 'calendar trash denied' USING ERRCODE = '42501';
    END IF;
    SELECT r.* INTO resource FROM account_platform.resources r WHERE r.id = p_event FOR UPDATE;
    IF NOT FOUND OR resource.owner_id <> actor
        OR resource.module <> 'M05' OR resource.kind <> 'event' THEN
        RAISE EXCEPTION 'calendar trash denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_event, p_expected_version, p_scope,
        p_confirmed)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.event.trash'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar trash command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF resource.deleted_at IS NOT NULL THEN
        RAISE EXCEPTION 'calendar Event already trashed' USING ERRCODE = '40001';
    END IF;
    IF e.version <> p_expected_version THEN
        RAISE EXCEPTION 'calendar version conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT FROM couple_calendar.event_series s WHERE s.event_id = p_event) <> (p_scope =
        'series') THEN
        RAISE EXCEPTION 'calendar trash scope mismatch' USING ERRCODE = '22023';
    END IF;

    SELECT COALESCE(array_agg(c.id), '{}'::UUID[]) INTO reminders
    FROM couple_calendar.event_reminder_configs c
    WHERE c.event_id = p_event AND c.enabled AND c.processed_at IS NULL;
    INSERT INTO account_platform.trashed_items(owner_id, space_id, source_module, source_type,
        source_id, title_key)
    SELECT actor, (SELECT g.space_id FROM account_platform.resource_grants g
        WHERE g.resource_id = p_event AND g.revoked_at IS NULL ORDER BY g.space_id LIMIT 1),
        'M05', 'event', p_event, e.title RETURNING id INTO item;
    INSERT INTO couple_calendar.event_trash_recoveries(trash_item_id, event_id, reminder_ids)
    VALUES (item, p_event, reminders);
    UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version+1
        WHERE id = p_event;
    PERFORM set_config('app.calendar_actor_id', actor::TEXT, TRUE);
    PERFORM set_config('app.calendar_history_suppress', 'on', TRUE);
    UPDATE couple_calendar.events SET version = version+1, updated_at = clock_timestamp()
    WHERE id = p_event RETURNING version INTO e.version;
    INSERT INTO couple_calendar.event_revisions(event_id, revision, actor_id, action, snapshot)
    VALUES (p_event, e.version, actor, 'trashed', jsonb_build_object(
        'title', e.title, 'category', e.category, 'description', e.description, 'status', e.status,
        'isAllDay', e.is_all_day, 'startDate', e.start_date, 'endDate', e.end_date,
        'timeZone', e.time_zone, 'startLocal', e.start_local, 'startAt', e.start_at,
        'endLocal', e.end_local, 'endAt', e.end_at, 'scope', p_scope));
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.event.trash', fingerprint, item);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.event.trash', p_event);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', p_event, e.version, 'calendar.event.trashed');
    RETURN item;
END;
$_$;

CREATE FUNCTION app_internal.update_calendar_preferences(
    p_hash TEXT,
    p_command UUID,
    p_expected BIGINT,
    p_week_start TEXT,
    p_default_view TEXT,
    p_show_personal BOOLEAN,
    p_show_shared BOOLEAN,
    p_show_counter BOOLEAN,
    p_offsets INTEGER[]
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    current_version BIGINT;
    next_version BIGINT;
    fingerprint TEXT;
    prior app_internal.command_receipts%ROWTYPE;
BEGIN
    IF actor IS NULL OR p_command IS NULL OR p_expected IS NULL OR p_expected < 0
        OR p_week_start NOT IN ('monday', 'sunday') OR p_default_view NOT IN ('month', 'week', 'day',
        'agenda')
        OR p_show_personal IS NULL OR p_show_shared IS NULL OR p_show_counter IS NULL
        OR p_offsets IS NULL OR cardinality(p_offsets) > 4 OR NOT (p_offsets <@ ARRAY[0, 10, 30, 60,
        1440]::INTEGER[]) THEN
        RAISE EXCEPTION 'invalid calendar preferences' USING ERRCODE = '22023';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND OR NOT EXISTS (SELECT FROM account_platform.sessions
        WHERE account_id = actor
        AND token_hash = p_hash AND revoked_at IS NULL AND expires_at > clock_timestamp()) THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_expected, p_week_start,
        p_default_view,
        p_show_personal, p_show_shared, p_show_counter, p_offsets)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.preferences.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar preferences command conflict'
                USING ERRCODE = '40001';
        END IF;
        RETURN (SELECT version FROM couple_calendar.personal_settings
            WHERE account_id = actor);
    END IF;
    SELECT version INTO current_version FROM couple_calendar.personal_settings
        WHERE account_id = actor FOR UPDATE;
    IF COALESCE(current_version, 0) <> p_expected THEN
        RAISE EXCEPTION 'calendar preferences version conflict' USING ERRCODE = '40001';
    END IF;
    INSERT INTO couple_calendar.personal_settings(account_id, week_start, default_view,
        show_personal,
        show_shared, show_counter, default_reminder_offsets)
    VALUES (actor, p_week_start, p_default_view, p_show_personal, p_show_shared, p_show_counter,
        p_offsets)
    ON CONFLICT(account_id) DO UPDATE SET week_start = excluded.week_start, default_view = excluded.default_view,
        show_personal = excluded.show_personal, show_shared = excluded.show_shared,
        show_counter = excluded.show_counter, default_reminder_offsets = excluded.default_reminder_offsets,
        version = couple_calendar.personal_settings.version+1, updated_at = clock_timestamp()
    RETURNING version INTO next_version;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.preferences.update', fingerprint, actor);
    RETURN next_version;
END
$$;
