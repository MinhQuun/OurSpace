-- Couple Calendar / Reminders

CREATE FUNCTION app_internal.anniversary_matches(
    original DATE,
    yearly BOOLEAN,
    policy TEXT,
    target DATE
)
RETURNS BOOLEAN
LANGUAGE sql IMMUTABLE STRICT
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT target = original OR (yearly AND target > original AND
        target = (original+make_interval(years => extract(year FROM target)::INT-extract(year
        FROM original)::INT))::DATE
        + CASE WHEN policy = 'mar_1' AND to_char(original, 'MMDD') = '0229'
        AND extract(day FROM make_date(extract(year FROM target)::INT, 3, 1)-1) = 28 THEN 1
        ELSE 0 END)
$$;

CREATE FUNCTION app_internal.calendar_is_quiet(
    p_instant TIMESTAMP WITH TIME ZONE,
    p_zone TEXT,
    p_from INTEGER,
    p_until INTEGER
)
RETURNS BOOLEAN
LANGUAGE sql STABLE STRICT
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE WHEN p_from > p_until THEN m >= p_from OR m < p_until
        ELSE m >= p_from AND m < p_until END
    FROM (SELECT floor(extract(epoch FROM (p_instant AT TIME ZONE p_zone)::TIME)/60)::INTEGER AS m)
        local_clock
$$;

CREATE FUNCTION app_internal.calendar_reminder_target(p_hash TEXT, p_event UUID, p_date DATE)
RETURNS TABLE(version BIGINT, day_key TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.version, COALESCE(x.override_start_date, p_date)::TEXT
        FROM couple_calendar.event_series s
    LEFT JOIN couple_calendar.event_occurrence_exceptions x ON x.series_event_id = s.event_id
        AND x.original_date = p_date
    WHERE s.event_id = p_event AND app_internal.can_read_resource(p_hash, p_event)
$$;

CREATE FUNCTION app_internal.configure_calendar_reminders(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_day DATE,
    p_version BIGINT,
    p_series_version BIGINT,
    p_start TIMESTAMP WITH TIME ZONE,
    p_end TIMESTAMP WITH TIME ZONE,
    p_offsets INTEGER[],
    p_enabled BOOLEAN
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    e couple_calendar.events%ROWTYPE;
    series couple_calendar.event_series%ROWTYPE;
    binding UUID;
    effective_day DATE;
    ZONE TEXT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    IF actor IS NULL OR p_command IS NULL OR p_day IS NULL OR p_enabled IS NULL
        OR p_offsets IS NULL OR cardinality(p_offsets) > 8 OR (p_enabled
        AND cardinality(p_offsets) = 0)
        OR EXISTS (SELECT FROM unnest(p_offsets) val WHERE val IS NULL
        OR val NOT BETWEEN 0 AND 525600) THEN
        RAISE EXCEPTION 'invalid reminder' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash, p_event)
        OR e.status IN ('cancelled', 'completed') THEN
        RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
    END IF;
    IF e.owner_id <> actor THEN
        SELECT g.id INTO binding FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p_event AND g.grantee_id = actor AND g.revoked_at IS NULL
            AND s.state = 'active'
        FOR SHARE OF g, s;
        IF binding IS NULL THEN
            RAISE EXCEPTION 'calendar access denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT * INTO series FROM couple_calendar.event_series WHERE event_id = p_event FOR SHARE;
    IF e.version IS DISTINCT FROM p_version OR series.version IS DISTINCT
        FROM p_series_version THEN
        RAISE EXCEPTION 'calendar changed' USING ERRCODE = '40001';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_event, p_day, p_offsets, p_enabled,
        binding)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.reminder.configure'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'reminder command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN;
    END IF;
    IF series.event_id IS NOT NULL AND NOT app_internal.calendar_matches_segment(p_event, p_day)
        THEN
        RAISE EXCEPTION 'invalid reminder day' USING ERRCODE = '22023';
    END IF;
    IF series.event_id IS NULL THEN
        IF p_day <> e.start_date THEN
            RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
        END IF;
        p_start := e.start_at;
        p_end := e.end_at;
    END IF;
    SELECT CASE WHEN x.is_cancelled THEN NULL ELSE COALESCE(x.override_start_date, p_day) END INTO
        effective_day
    FROM couple_calendar.event_occurrence_exceptions x WHERE x.series_event_id = p_event
        AND x.original_date = p_day;
    IF NOT FOUND THEN
        effective_day := p_day;
    END IF;
    IF effective_day IS NULL OR p_day < e.start_date OR p_day > (series.recurrence_rule->>'endDate')::DATE
        THEN
        RAISE EXCEPTION 'invalid occurrence' USING ERRCODE = '22023';
    END IF;
    IF e.is_all_day THEN
        SELECT timezone INTO ZONE FROM account_platform.personal_preferences
            WHERE user_id = actor;
        ZONE := COALESCE(ZONE, 'Asia/Ho_Chi_Minh');
        p_start := effective_day::TIMESTAMP AT TIME ZONE ZONE;
        p_end := (effective_day+COALESCE(e.end_date-e.start_date, 0)+1)::TIMESTAMP AT TIME ZONE ZONE;
    END IF;
    IF p_start IS NULL OR p_end IS NULL OR p_start >= p_end OR (p_enabled
        AND p_end <= now()) THEN
        RAISE EXCEPTION 'invalid reminder time' USING ERRCODE = '22023';
    END IF;
    UPDATE couple_calendar.event_reminder_configs SET enabled = FALSE,
        state = CASE WHEN state = 'processed' THEN state ELSE 'cancelled' END
    WHERE event_id = p_event AND recipient_id = actor AND occurrence_date = p_day;
    INSERT INTO couple_calendar.event_reminder_configs AS c
    (event_id, recipient_id, grant_id, occurrence_date, starts_at, ends_at, offset_minutes, enabled,
        state)
    SELECT DISTINCT p_event, actor, binding, p_day, p_start, p_end, val, p_enabled,
        CASE WHEN p_enabled THEN 'scheduled' ELSE 'cancelled' END FROM unnest(p_offsets) val
    ON CONFLICT(event_id, recipient_id, occurrence_date, offset_minutes) DO UPDATE
    SET enabled = excluded.enabled, starts_at = excluded.starts_at, ends_at = excluded.ends_at,
        grant_id = binding,
        state = CASE WHEN c.processed_at IS NULL THEN excluded.state
        ELSE 'processed' END;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.reminder.configure', fingerprint, p_event);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.reminder.configure', p_event);
END;
$$;

CREATE FUNCTION app_internal.fence_anniversary_reminders()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    revoked UUID;
    frozen UUID;
    removed UUID;
BEGIN
    CASE TG_TABLE_NAME
    WHEN 'resource_grants' THEN revoked := NEW.id;
    WHEN 'couple_spaces' THEN frozen := NEW.id;
    WHEN 'resources' THEN removed := NEW.id;
    END CASE;
    WITH affected AS (
        DELETE FROM couple_calendar.anniversary_reminders c
        WHERE c.grant_id = revoked OR c.anniversary_id = removed OR
        (frozen IS NOT NULL AND c.grant_id IN (SELECT id FROM account_platform.resource_grants
        WHERE space_id = frozen))
        RETURNING c.anniversary_id, c.recipient_id
    )
    UPDATE account_platform.notifications n SET hidden_at = clock_timestamp()
    FROM affected a WHERE n.recipient_id = a.recipient_id AND n.source_id = a.anniversary_id
        AND n.source_module = 'M05' AND n.notification_type = 'calendar_reminder'
        AND n.hidden_at IS NULL;
    RETURN NEW;
    END
$$;

CREATE FUNCTION app_internal.invalidate_calendar_reminders()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID;
    who UUID;
    lower_day DATE;
    upper_day DATE;
    space_key UUID;
BEGIN
    CASE TG_TABLE_NAME
    WHEN 'resource_grants' THEN target := NEW.resource_id;
    who := NEW.grantee_id;
    WHEN 'couple_spaces' THEN space_key := NEW.id;
    WHEN 'resources' THEN target := NEW.id;
    WHEN 'events' THEN target := NEW.id;
    WHEN 'event_occurrence_exceptions' THEN
    target := NEW.series_event_id;
    lower_day := NEW.original_date;
    upper_day := lower_day;
    WHEN 'event_series' THEN
    target := NEW.event_id;
    IF NEW.recurrence_rule-'endDate'-'count' = OLD.recurrence_rule-'endDate'-'count' THEN
    lower_day := (NEW.recurrence_rule->>'endDate')::DATE+1;
    END IF;
    WHEN 'event_occurrence_edits' THEN
        target := NEW.series_event_id;
        IF NEW.scope <> 'entire_series' THEN
            lower_day := NEW.original_date;
        END IF;
        IF NEW.scope = 'this_occurrence' THEN
            upper_day := lower_day;
        END IF;
    END CASE;
    WITH affected AS (
        UPDATE couple_calendar.event_reminder_configs c SET enabled = FALSE,
        state = CASE WHEN c.state = 'processed' THEN c.state ELSE 'cancelled' END
        WHERE (c.event_id = target OR c.grant_id IN (SELECT g.id FROM account_platform.resource_grants
        g WHERE g.space_id = space_key))
        AND (who IS NULL OR c.recipient_id = who)
        AND (lower_day IS NULL OR c.occurrence_date >= lower_day)
        AND (upper_day IS NULL OR c.occurrence_date <= upper_day)
        RETURNING c.id, c.recipient_id
    )
    UPDATE account_platform.notifications n SET hidden_at = now()
    FROM affected a WHERE n.recipient_id = a.recipient_id AND n.dedup_key = 'm05:' || a.id::TEXT
        AND n.hidden_at IS NULL;
    RETURN NEW;
    END;
$$;

CREATE FUNCTION app_internal.my_anniversary_reminders(p_hash TEXT)
RETURNS TABLE(anniversary_id UUID, days_before INTEGER[], revision BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT c.anniversary_id, c.days_before, c.revision
    FROM couple_calendar.anniversary_reminders c
    WHERE c.recipient_id = app_internal.session_actor(p_hash)
        AND app_internal.can_read_resource(p_hash, c.anniversary_id)
        AND (c.grant_id IS NULL OR EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.id = c.grant_id AND g.revoked_at IS NULL))
$$;

CREATE FUNCTION app_internal.process_anniversary_reminders(p_hash TEXT)
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    ZONE TEXT;
    pref account_platform.notification_preferences%ROWTYPE;
    quiet BOOLEAN;
    item record;
    skipped BOOLEAN;
    created INTEGER := 0;
BEGIN
    IF actor IS NULL THEN
        RETURN 0;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('calendar.reminders:' || actor::TEXT, 0));
    SELECT * INTO pref FROM account_platform.notification_preferences
        WHERE account_id = actor;
    SELECT timezone INTO ZONE FROM account_platform.personal_preferences
        WHERE user_id = actor;
    ZONE := COALESCE(ZONE, 'Asia/Ho_Chi_Minh');
    quiet := COALESCE(pref.quiet_hours_enabled, FALSE) AND
    app_internal.calendar_is_quiet(now(), ZONE, pref.quiet_start_minutes, pref.quiet_end_minutes);
    FOR item IN
    SELECT a.id, a.reference_timezone AS tz, d.days, (now() AT TIME ZONE a.reference_timezone)::DATE
        AS today
    FROM app_internal.my_anniversary_reminders(p_hash) mine
    JOIN couple_calendar.anniversaries a ON a.id = mine.anniversary_id
    JOIN couple_calendar.anniversary_reminders c ON c.anniversary_id = a.id
        AND c.recipient_id = actor
    CROSS JOIN LATERAL unnest(c.days_before) AS d(days)
    WHERE app_internal.anniversary_matches(a.original_date, a.yearly, a.feb_29_policy,
        (now() AT TIME ZONE a.reference_timezone)::DATE+d.days)
    FOR UPDATE OF c
    LOOP
        skipped := pref.enabled IS FALSE OR pref.type_preferences->'calendar_reminder' = 'false'::JSONB;
        IF quiet AND pref.type_preferences->'calendar_defer' = 'true'::JSONB
            AND skipped IS NOT TRUE
        THEN
            CONTINUE;
        END IF;
        -- A hidden delivery receipt prevents replay after quiet hours or re-enabling.
        INSERT INTO account_platform.notifications(recipient_id, notification_type, source_module,
            source_id,
            title_key, body_key, link_href, dedup_key, expires_at, hidden_at)
        VALUES (actor, 'calendar_reminder', 'M05', item.id, 'calendar.reminder.title',
            'calendar.reminder.body', '/calendar', 'm05:anniversary:' || item.id::TEXT || ':' ||
            (item.today+item.days-DATE '2000-01-01')::TEXT || ':' || item.days::TEXT,
            (item.today+1)::TIMESTAMP AT TIME ZONE item.tz, CASE WHEN quiet
            OR skipped THEN now() END)
        ON CONFLICT(recipient_id, dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;
        IF FOUND AND NOT quiet AND skipped IS NOT TRUE THEN
            created := created+1;
        END IF;
    END LOOP;
    RETURN created;
END
$$;

CREATE FUNCTION app_internal.process_due_calendar_reminders(p_hash TEXT)
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    pref account_platform.notification_preferences%ROWTYPE;
    ZONE TEXT;
    quiet BOOLEAN;
    item record;
    created INTEGER := 0;
BEGIN
    IF actor IS NULL THEN
        RETURN 0;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('calendar.reminders:' || actor::TEXT, 0));
    SELECT * INTO pref FROM account_platform.notification_preferences
        WHERE account_id = actor;
    SELECT timezone INTO ZONE FROM account_platform.personal_preferences
        WHERE user_id = actor;
    ZONE := COALESCE(ZONE, 'Asia/Ho_Chi_Minh');
    quiet := pref.quiet_hours_enabled AND app_internal.calendar_is_quiet(now(), ZONE, pref.quiet_start_minutes,
        pref.quiet_end_minutes);
    FOR item IN
    SELECT c.*, e.status FROM couple_calendar.event_reminder_configs c
    JOIN couple_calendar.events e ON e.id = c.event_id
    WHERE c.recipient_id = actor AND c.enabled AND c.state IN ('scheduled', 'deferred')
        AND c.starts_at-make_interval(mins => c.offset_minutes) <= now()
    ORDER BY c.starts_at, c.offset_minutes DESC, c.id FOR UPDATE OF c
    LOOP
        IF item.status IN ('cancelled', 'completed') OR NOT app_internal.can_read_resource(p_hash,
            item.event_id)
            OR (item.grant_id IS NOT NULL AND NOT EXISTS (SELECT FROM account_platform.resource_grants
            g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            WHERE g.id = item.grant_id
            AND g.revoked_at IS NULL AND s.state = 'active')) THEN
            UPDATE couple_calendar.event_reminder_configs SET state = 'cancelled', enabled = FALSE
                WHERE id = item.id;
        ELSIF item.ends_at <= now() OR (item.starts_at <= now() AND item.offset_minutes > 0)
            OR pref.enabled IS FALSE OR pref.type_preferences->'calendar_reminder' = 'false'::JSONB
            OR (pref.quiet_hours_enabled AND pref.type_preferences->'calendar_defer' IS DISTINCT
            FROM 'true'::JSONB
            AND app_internal.calendar_is_quiet(item.starts_at-make_interval(mins => item.offset_minutes),
            ZONE, pref.quiet_start_minutes, pref.quiet_end_minutes))
            OR EXISTS (SELECT FROM couple_calendar.event_reminder_configs newer
            WHERE newer.event_id = item.event_id AND newer.recipient_id = actor
            AND newer.occurrence_date = item.occurrence_date
            AND newer.enabled AND newer.offset_minutes < item.offset_minutes
            AND newer.starts_at-make_interval(mins => newer.offset_minutes) <= now()) THEN
            UPDATE couple_calendar.event_reminder_configs SET state = 'skipped'
                WHERE id = item.id;
        ELSIF quiet THEN
            UPDATE couple_calendar.event_reminder_configs SET state = CASE
            WHEN pref.type_preferences->'calendar_defer' = 'true'::JSONB THEN 'deferred'
                ELSE 'skipped' END WHERE id = item.id;
        ELSE
            -- Never copy an Event or linked source preview into the notification.
            INSERT INTO account_platform.notifications(recipient_id, notification_type,
                source_module, source_id,
                title_key, body_key, link_href, dedup_key, expires_at)
            VALUES (actor, 'calendar_reminder', 'M05', item.event_id, 'calendar.reminder.title',
                'calendar.reminder.body', '/calendar/events/' || item.event_id::TEXT, 'm05:' || item.id::TEXT,
                CASE WHEN item.offset_minutes = 0 THEN item.ends_at
                ELSE item.starts_at END)
            ON CONFLICT(recipient_id, dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;
            IF FOUND THEN
                created := created+1;
            END IF;
            UPDATE couple_calendar.event_reminder_configs SET state = 'processed', processed_at =
                now() WHERE id = item.id;
        END IF;
    END LOOP;
    RETURN created;
END;
$$;

CREATE FUNCTION app_internal.read_calendar_reminders(p_hash TEXT, p_event UUID, p_day DATE)
RETURNS TABLE(
    offset_minutes INTEGER,
    enabled BOOLEAN,
    state TEXT,
    due_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT c.offset_minutes, c.enabled, c.state, c.starts_at-make_interval(mins => c.offset_minutes)
    FROM couple_calendar.event_reminder_configs c
    WHERE c.event_id = p_event AND c.recipient_id = app_internal.session_actor(p_hash)
        AND c.occurrence_date = p_day AND app_internal.can_read_resource(p_hash, c.event_id)
        AND (c.grant_id IS NULL OR EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.id = c.grant_id AND g.revoked_at IS NULL))
    ORDER BY c.offset_minutes
$$;

CREATE FUNCTION app_internal.register_anniversary(
    p_session_hash TEXT,
    p_command UUID,
    p_name TEXT,
    p_type TEXT,
    p_original_date DATE,
    p_reference_timezone TEXT,
    p_yearly BOOLEAN,
    p_feb_29_policy TEXT,
    p_counter_mode TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    anniversary_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_name IS NULL OR p_type IS NULL
        OR p_original_date IS NULL OR p_reference_timezone IS NULL
        OR p_yearly IS NULL
        OR p_feb_29_policy IS NULL OR p_counter_mode IS NULL THEN
        RAISE EXCEPTION 'invalid anniversary' USING ERRCODE = '22023';
    END IF;
    IF length(btrim(p_name)) NOT BETWEEN 1 AND 120
        OR length(btrim(p_type)) NOT BETWEEN 1 AND 60
        OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_reference_timezone)
        OR p_feb_29_policy NOT IN ('feb_28', 'mar_1')
        OR p_counter_mode NOT IN ('elapsed', 'ordinal') THEN
        RAISE EXCEPTION 'invalid anniversary fields' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND OR app_internal.session_actor(p_session_hash) IS DISTINCT
        FROM actor THEN
        RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash AND expires_at > clock_timestamp()
        AND revoked_at IS NULL) THEN
        RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        btrim(p_name), btrim(p_type), p_original_date, p_reference_timezone, p_yearly,
        p_feb_29_policy, p_counter_mode
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'anniversary.register'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'anniversary command conflict' USING ERRCODE = '22023';
        END IF;
        PERFORM 1 FROM account_platform.resources WHERE id = prior.result_ref
            AND owner_id = actor AND deleted_at IS NULL FOR SHARE;
        IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash, prior.result_ref)
            OR NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id = actor
            AND token_hash = p_session_hash AND expires_at > clock_timestamp()
            AND revoked_at IS NULL) THEN
            RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;
    anniversary_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (anniversary_id, 'M05', 'anniversary', actor, 'standard');
    INSERT INTO couple_calendar.anniversaries(
        id, owner_id, name, anniversary_type, original_date, reference_timezone, yearly,
        feb_29_policy, counter_mode
    ) VALUES (
        anniversary_id, actor, btrim(p_name), btrim(p_type), p_original_date, p_reference_timezone,
        p_yearly, p_feb_29_policy, p_counter_mode
    );
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'anniversary.register', fingerprint, anniversary_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'anniversary.register', anniversary_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', anniversary_id, 1, 'anniversary.registered');
    RETURN anniversary_id;
END;
$$;

CREATE FUNCTION app_internal.set_anniversary_reminders(
    p_hash TEXT,
    p_command UUID,
    p_id UUID,
    p_revision BIGINT,
    p_days INTEGER[]
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    creator UUID;
    bound_grant UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    space_key UUID;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL OR p_revision IS NULL OR p_revision < 0 OR p_days IS NULL
        OR NOT p_days <@ ARRAY[0, 1, 7] OR cardinality(p_days) <> (SELECT count(DISTINCT d)
        FROM unnest(p_days) d)
    THEN
        RAISE EXCEPTION 'invalid offsets' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('calendar.reminders:' || actor::TEXT, 0));
    SELECT owner_id INTO creator FROM couple_calendar.anniversaries
        WHERE id = p_id;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash, p_id) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF creator <> actor THEN
        SELECT g.id, g.space_id INTO bound_grant, space_key FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
        WHERE g.resource_id = p_id AND g.grantee_id = actor AND g.revoked_at IS NULL
            AND g.role IN ('viewer', 'editor');
        IF NOT FOUND OR app_internal.lock_active_space_write(p_hash, space_key) IS DISTINCT
            FROM actor
        THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    ELSE
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
            AND token_hash = p_hash
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    -- Match revoke_resource_grant lock order before checking the live binding.
    PERFORM 1 FROM account_platform.resources WHERE id = p_id AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF bound_grant IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resource_grants WHERE id = bound_grant
            AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF app_internal.session_actor(p_hash) IS DISTINCT FROM actor OR NOT app_internal.can_read_resource
        (p_hash, p_id)
    THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, p_revision, p_days, bound_grant)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.action <> 'anniversary.reminders' OR prior.module <> 'M05'
            OR prior.request_hash <> fingerprint
        THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        RETURN TRUE;
    END IF;
    IF p_revision <> COALESCE((SELECT revision FROM couple_calendar.anniversary_reminders
        WHERE recipient_id = actor AND anniversary_id = p_id), 0)
    THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    INSERT INTO couple_calendar.anniversary_reminders(anniversary_id, recipient_id, grant_id,
        days_before)
    VALUES (p_id, actor, bound_grant, p_days)
    ON CONFLICT(recipient_id, anniversary_id) DO UPDATE SET days_before = p_days, grant_id =
        bound_grant, revision = p_revision+1;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'anniversary.reminders', fingerprint, p_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'anniversary.reminders', p_id);
    RETURN TRUE;
END
$$;

CREATE FUNCTION app_internal.update_anniversary_original_date(
    p_session_hash TEXT,
    p_command UUID,
    p_anniversary UUID,
    p_version BIGINT,
    p_original_date DATE
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    owner UUID;
    bound_grant UUID;
    space_key UUID;
    current_version BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_anniversary IS NULL
        OR p_version IS NULL
        OR p_original_date IS NULL THEN
        RAISE EXCEPTION 'invalid anniversary update' USING ERRCODE = '22023';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_anniversary, p_version,
        p_original_date)::TEXT, 'UTF8')), 'hex');
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    -- Match the shared write and revoke lock order before inspecting any receipt.
    SELECT owner_id INTO owner FROM couple_calendar.anniversaries WHERE id = p_anniversary;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
    END IF;
    IF owner = actor THEN
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
            AND token_hash = p_session_hash
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
        IF NOT FOUND OR app_internal.session_actor(p_session_hash) IS DISTINCT
            FROM actor THEN
            RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
        END IF;
    ELSE
        SELECT g.id, g.space_id INTO bound_grant, space_key FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
        WHERE g.resource_id = p_anniversary AND g.grantee_id = actor
            AND g.revoked_at IS NULL AND g.role = 'editor';
        IF NOT FOUND OR app_internal.lock_active_space_write(p_session_hash, space_key) IS DISTINCT
            FROM actor THEN
            RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = p_anniversary
        AND owner_id = owner
        AND module = 'M05' AND kind = 'anniversary' AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
    END IF;
    IF bound_grant IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resource_grants WHERE id = bound_grant
            AND space_id = space_key
            AND resource_id = p_anniversary AND grantee_id = actor
            AND revoked_at IS NULL AND role = 'editor' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT version INTO current_version FROM couple_calendar.anniversaries
        WHERE id = p_anniversary FOR UPDATE;
    IF NOT FOUND OR app_internal.session_actor(p_session_hash) IS DISTINCT
        FROM actor
        OR NOT app_internal.can_read_resource(p_session_hash, p_anniversary)
        OR NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash AND expires_at > clock_timestamp()
        AND revoked_at IS NULL) THEN
        RAISE EXCEPTION 'anniversary denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'anniversary.update_original_date'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'anniversary command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN p_version+1;
    END IF;

    IF current_version <> p_version THEN
        RAISE EXCEPTION 'anniversary version conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE couple_calendar.anniversaries SET original_date = p_original_date,
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_anniversary;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'anniversary.update_original_date', fingerprint, p_anniversary);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'anniversary.update_original_date',
        p_anniversary);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', p_anniversary, current_version+1,
        'anniversary.original_date_updated');
    RETURN current_version+1;
END;
$$;
