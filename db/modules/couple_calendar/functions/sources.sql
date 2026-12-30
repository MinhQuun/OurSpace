-- Couple Calendar / Sources

CREATE FUNCTION app_internal.add_calendar_source_event(
    p_hash TEXT,
    p_command UUID,
    p_source UUID,
    p_source_version BIGINT,
    p_title TEXT,
    p_category TEXT,
    p_description TEXT,
    p_status TEXT,
    p_schedule JSONB,
    p_location TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    target UUID;
    binding UUID;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL OR p_source IS NULL OR COALESCE(p_source_version, 0) < 1
        OR COALESCE(p_status, '') NOT IN ('tentative', 'confirmed')
        OR app_internal.valid_calendar_schedule(p_schedule) IS NOT TRUE THEN
        RAISE EXCEPTION 'invalid source event' USING ERRCODE = '22023';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_source, p_source_version,
        p_title, p_category, p_description, p_status, p_schedule, p_location)::TEXT, 'UTF8')), 'hex');
    -- Serialize retries separately. Legacy linking locks the resource before the
    -- generic command lock. The receipts primary key fences cross-operation reuse.
    PERFORM pg_advisory_xact_lock(hashtextextended('calendar.source.add:' || actor::TEXT || ':' ||
        p_command::TEXT, 0));
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.source.add'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'source command conflict' USING ERRCODE = '40001';
        END IF;
        binding := prior.result_ref;
        SELECT l.event_id INTO target FROM couple_calendar.event_source_links l
        WHERE l.id = binding AND l.source_resource_id = p_source;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
        END IF;
    END IF;

    PERFORM app_internal.lock_calendar_write(p_hash, target, p_source);
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    IF target IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resources WHERE id = target FOR SHARE;
    END IF;
    PERFORM 1 FROM account_platform.resources WHERE id = p_source AND deleted_at IS NULL
        AND ((module = 'M03' AND kind = 'date_plan') OR (module = 'M04'
        AND kind = 'activity')) FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash, p_source) THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT FROM account_platform.resources WHERE id = p_source
        AND owner_id = actor) THEN
        PERFORM 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
        WHERE g.resource_id = p_source AND g.grantee_id = actor AND g.role = 'editor'
            AND g.revoked_at IS NULL FOR SHARE OF g;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF binding IS NULL THEN
        IF NOT EXISTS (SELECT FROM account_platform.resources WHERE id = p_source
            AND version = p_source_version) THEN
            RAISE EXCEPTION 'source version conflict' USING ERRCODE = '40001';
        END IF;
        -- Each internal operation records its normal audit and outbox entries.
        target := app_internal.register_calendar_event_with_recurrence(
            p_hash, gen_random_uuid(), p_title, p_category, p_description, p_status,
            (p_schedule->>0)::BOOLEAN, (p_schedule->>1)::DATE, (p_schedule->>2)::DATE, p_schedule->>
            3,
            (p_schedule->>4)::TIMESTAMP, (p_schedule->>5)::TIMESTAMPTZ, (p_schedule->>6)::SMALLINT,
            (p_schedule->>7)::TIMESTAMP, (p_schedule->>8)::TIMESTAMPTZ, (p_schedule->>9)::SMALLINT,
            NULL, p_location);
        binding := app_internal.link_calendar_source(p_hash, gen_random_uuid(), target, p_source,
            'calendar', 'event', NULL, 1, p_source_version);
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (actor, p_command, 'M05', 'calendar.source.add', fingerprint, binding);
    END IF;
    -- A receipt does not confer access or recreate a removed link.
    IF NOT app_internal.can_propose_calendar_source(p_hash, target, binding)
        OR NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp()) THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    RETURN target;
END
$$;

CREATE FUNCTION app_internal.can_propose_calendar_source(
    p_hash TEXT,
    p_event UUID,
    p_link UUID
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT FROM couple_calendar.event_source_links l
        JOIN account_platform.resources s ON s.id = l.source_resource_id
        JOIN account_platform.resources e ON e.id = l.event_id
        WHERE l.event_id = p_event AND l.id = p_link AND e.module = 'M05'
        AND e.kind = 'event'
        AND l.state IN ('linked', 'pending_sync', 'conflict') AND l.scope = 'event'
        AND l.source_module IN ('M03', 'M04') AND s.module = l.source_module
        AND e.deleted_at IS NULL AND s.deleted_at IS NULL
        AND app_internal.can_read_resource(p_hash, e.id)
        AND app_internal.can_read_resource(p_hash, s.id)
        AND app_internal.calendar_space_writable(e.id)
        AND app_internal.calendar_space_writable(s.id)
        AND (s.owner_id = app_internal.session_actor(p_hash) OR EXISTS (
        SELECT FROM account_platform.resource_grants g WHERE g.resource_id = s.id
        AND g.grantee_id = app_internal.session_actor(p_hash) AND g.role = 'editor'
        AND g.revoked_at IS NULL))
    )
$$;

CREATE FUNCTION app_internal.can_resolve_calendar_source(
    p_hash TEXT,
    p_event UUID,
    p_link UUID
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT FROM couple_calendar.event_source_links l
        JOIN account_platform.resources s ON s.id = l.source_resource_id
        JOIN account_platform.resources e ON e.id = l.event_id
        WHERE l.event_id = p_event AND l.id = p_link AND e.module = 'M05'
        AND e.kind = 'event'
        AND l.state IN ('linked', 'pending_sync', 'conflict') AND l.scope = 'event'
        AND l.source_module IN ('M03', 'M04') AND s.module = l.source_module
        AND e.deleted_at IS NULL AND s.deleted_at IS NULL
        AND app_internal.can_manage_calendar_event(p_hash, e.id)
        AND app_internal.can_read_resource(p_hash, s.id)
        AND app_internal.calendar_space_writable(s.id)
    )
$$;

CREATE FUNCTION app_internal.can_unlink_event_source(p_hash TEXT, p_event UUID, p_link UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT FROM couple_calendar.event_source_links l
        JOIN account_platform.resources s ON s.id = l.source_resource_id
        JOIN account_platform.resources e ON e.id = l.event_id
        WHERE l.event_id = p_event AND l.id = p_link AND e.deleted_at IS NULL
        AND s.deleted_at IS NULL
        AND app_internal.calendar_space_writable(e.id) AND app_internal.calendar_space_writable(s.id)
        AND app_internal.can_read_resource(p_hash, e.id)
        AND app_internal.can_read_resource(p_hash, s.id)
        AND (s.owner_id = app_internal.session_actor(p_hash) OR EXISTS (
        SELECT FROM account_platform.resource_grants g WHERE g.resource_id = s.id
        AND g.grantee_id = app_internal.session_actor(p_hash) AND g.role = 'editor'
        AND g.revoked_at IS NULL))
        AND (l.source_module <> 'M01' OR EXISTS (
        SELECT FROM app_internal.browse_diary(p_hash, jsonb_build_object('entryId', s.id, 'status',
        'active')) AS visible(entry)
        WHERE visible.entry->>'id' = s.id::TEXT))
    )
$$;

CREATE FUNCTION app_internal.link_calendar_source(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_source UUID,
    p_purpose TEXT,
    p_scope TEXT,
    p_occurrence DATE,
    p_event_version BIGINT,
    p_source_version BIGINT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    e couple_calendar.events%ROWTYPE;
    er account_platform.resources%ROWTYPE;
    sr account_platform.resources%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    link_id UUID;
    fingerprint TEXT;
BEGIN
    PERFORM app_internal.lock_calendar_write($1, $3, $4);
    IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_source IS NULL
        OR p_purpose <> 'calendar' OR p_scope NOT IN ('event', 'series', 'occurrence')
        OR (p_scope = 'occurrence') <> (p_occurrence IS NOT NULL)
        OR p_event_version < 1 OR p_source_version < 1 THEN
        RAISE EXCEPTION 'invalid calendar source link' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event FOR UPDATE;
    SELECT * INTO er FROM account_platform.resources WHERE id = p_event FOR UPDATE;
    SELECT * INTO sr FROM account_platform.resources WHERE id = p_source FOR UPDATE;
    IF e.id IS NULL OR er.id IS NULL OR er.module <> 'M05' OR er.kind <> 'event'
        OR er.deleted_at IS NOT NULL
        OR e.version <> p_event_version THEN
        RAISE EXCEPTION 'calendar source link conflict' USING ERRCODE = '40001';
    END IF;
    IF NOT (e.owner_id = actor OR EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = p_event AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL))
        OR NOT app_internal.can_read_resource(p_hash, p_event) THEN
        RAISE EXCEPTION 'calendar source link denied' USING ERRCODE = '42501';
    END IF;
    IF sr.id IS NULL OR NOT ((sr.module = 'M01' AND sr.kind = 'diary_entry')
        OR (sr.module = 'M03' AND sr.kind = 'date_plan') OR (sr.module = 'M04'
        AND sr.kind = 'activity'))
        OR sr.deleted_at IS NOT NULL OR sr.version <> p_source_version
        OR NOT (sr.owner_id = actor OR EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = p_source AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL))
        OR NOT app_internal.can_read_resource(p_hash, p_source)
        OR (sr.module = 'M01' AND NOT EXISTS (
        SELECT FROM app_internal.browse_diary(p_hash, jsonb_build_object(
        'entryId', p_source, 'status', 'active')) AS visible(entry)
        WHERE visible.entry->>'id' = p_source::TEXT)) THEN
        RAISE EXCEPTION 'calendar source link denied' USING ERRCODE = '42501';
    END IF;
    IF p_scope IN ('series', 'occurrence') AND NOT EXISTS (
        SELECT FROM couple_calendar.event_series s WHERE s.event_id = p_event) THEN
        RAISE EXCEPTION 'calendar source recurrence scope mismatch'
            USING ERRCODE = '22023';
    END IF;
    IF p_scope = 'occurrence' AND (p_occurrence < e.start_date OR EXISTS (
        SELECT FROM couple_calendar.event_series s WHERE s.event_id = p_event
        AND s.recurrence_rule ? 'endDate'
        AND p_occurrence > (s.recurrence_rule->>'endDate')::DATE)) THEN
        RAISE EXCEPTION 'calendar occurrence unavailable' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_event, p_source, p_purpose, p_scope,
        p_occurrence, p_event_version, p_source_version)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.source.link'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar source link command conflict'
                USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF p_scope = 'occurrence' AND NOT EXISTS (
        SELECT FROM couple_calendar.event_series s WHERE s.event_id = p_event
        AND e.status <> 'cancelled'
        AND CASE WHEN EXISTS (
        SELECT FROM couple_calendar.event_occurrence_edits d WHERE d.series_event_id = p_event
        AND d.changes ? 'pattern' AND (d.scope = 'entire_series' OR d.original_date <= p_occurrence)
    ) THEN app_internal.calendar_matches_segment(p_event, p_occurrence)
        ELSE app_internal.calendar_root_matches(e.start_date, s.recurrence_rule, p_occurrence) END
        AND app_internal.calendar_pattern_slot_available(p_event, p_occurrence)
    ) THEN
        RAISE EXCEPTION 'calendar occurrence unavailable' USING ERRCODE = '22023';
    END IF;
    SELECT id INTO link_id FROM couple_calendar.event_source_links
    WHERE source_resource_id = p_source AND purpose = p_purpose AND state IN ('linked',
        'pending_sync', 'conflict');
    IF link_id IS NOT NULL THEN
        RAISE EXCEPTION 'calendar source already linked' USING ERRCODE = '40001';
    END IF;
    INSERT INTO couple_calendar.event_source_links(event_id, source_resource_id, source_module,
        purpose, scope,
        occurrence_key, created_by, updated_by, confirmed_event_version, confirmed_source_version)
    VALUES (p_event, p_source, sr.module, p_purpose, p_scope, p_occurrence, actor, actor, e.version,
        sr.version)
    RETURNING id INTO link_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.source.link', fingerprint, link_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.source.link', p_event);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', link_id, 1, 'calendar.source.linked');
    RETURN link_id;
END
$_$;

CREATE FUNCTION app_internal.list_calendar_event_sources(p_hash TEXT, p_event UUID)
RETURNS TABLE(
    link_id UUID,
    source_module TEXT,
    scope TEXT,
    occurrence_key DATE,
    state TEXT,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT l.id, l.source_module, l.scope, l.occurrence_key, l.state, l.version
    FROM couple_calendar.event_source_links l
    WHERE l.event_id = p_event AND l.state IN ('linked', 'pending_sync', 'conflict')
        AND app_internal.can_read_resource(p_hash, p_event)
        AND app_internal.can_read_resource(p_hash, l.source_resource_id)
        AND EXISTS (SELECT FROM account_platform.resources r WHERE r.id = l.source_resource_id
        AND r.deleted_at IS NULL)
        AND (l.source_module <> 'M01' OR EXISTS (
        SELECT FROM app_internal.browse_diary(p_hash, jsonb_build_object(
        'entryId', l.source_resource_id, 'status', 'active')) AS visible(entry)
        WHERE visible.entry->>'id' = l.source_resource_id::TEXT))
    ORDER BY l.created_at, l.id
$$;

CREATE FUNCTION app_internal.mark_calendar_source_pending()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    guard TEXT := COALESCE(current_setting('app.calendar_skip_source_sync', TRUE), '');
    actor UUID := NULLIF(current_setting('app.calendar_actor_id', TRUE), '')::UUID;
    link record;
    next_version BIGINT;
    pending_command UUID;
BEGIN
    IF actor IS NULL THEN
        RETURN NEW;
    END IF;
    FOR link IN SELECT l.id FROM couple_calendar.event_source_links l
    WHERE l.event_id = NEW.id AND l.source_module IN ('M03', 'M04')
        AND l.scope = 'event' AND l.state IN ('linked', 'pending_sync')
        AND l.id::TEXT <> guard
    ORDER BY l.id FOR UPDATE
    LOOP
        UPDATE couple_calendar.event_source_links SET state = 'pending_sync', pending_schedule =
            NULL,
            proposed_source_version = NULL, version = version+1, updated_by = actor, updated_at =
            clock_timestamp()
        WHERE id = link.id RETURNING version INTO next_version;
        pending_command := gen_random_uuid();
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (actor, pending_command, 'M05', 'calendar.source.pending',
            encode(sha256(convert_to(jsonb_build_array(link.id, NEW.id, NEW.version, next_version)::TEXT,
            'UTF8')), 'hex'),
            link.id);
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), actor, pending_command, 'M05', 'calendar.source.schedule.pending',
            NEW.id);
        INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
            source_revision, event_type)
        VALUES (gen_random_uuid(), actor, pending_command, 'M05', link.id, next_version,
            'calendar.source.schedule.pending');
    END LOOP;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.release_purged_calendar_links(p_event UUID, p_owner UUID)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    link record;
    cmd UUID;
BEGIN
    IF NOT EXISTS (
        SELECT FROM account_platform.resources r
        WHERE r.id = p_event AND r.owner_id = p_owner AND r.module = 'M05'
        AND r.kind = 'event'
        AND r.deleted_at IS NOT NULL
    ) OR EXISTS (
        SELECT FROM account_platform.trashed_items t
        WHERE t.source_id = p_event AND t.source_module = 'M05' AND t.source_type = 'event'
        AND t.state = 'trashed'
    ) THEN
        RETURN;
    END IF;

    -- UPDATE rechecks state after waiting for a concurrent explicit unlink.
    FOR link IN
    UPDATE couple_calendar.event_source_links
    SET state = 'unlinked', version = version+1, updated_at = clock_timestamp(), updated_by =
        p_owner
    WHERE event_id = p_event AND state <> 'unlinked'
    RETURNING id, version
    LOOP
        cmd := gen_random_uuid();
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (p_owner, cmd, 'M05', 'calendar.source.purge',
            encode(sha256(convert_to(jsonb_build_array(p_event, link.id, link.version)::TEXT, 'UTF8')),
            'hex'), link.id);
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), p_owner, cmd, 'M05', 'calendar.source.purge', p_event);
        INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
            source_revision, event_type)
        VALUES (gen_random_uuid(), p_owner, cmd, 'M05', link.id, link.version,
            'calendar.source.unlinked');
    END LOOP;
    UPDATE media_library.media_usage_links SET revoked_at = clock_timestamp(), revoked_by = p_owner
    WHERE consumer_module = 'M05' AND consumer_resource_id = p_event
        AND usage_type = 'event'
        AND revoked_at IS NULL;
END
$$;

CREATE FUNCTION app_internal.sync_calendar_source_time(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_link UUID,
    p_event_version BIGINT,
    p_link_version BIGINT,
    p_source_version BIGINT,
    p_action TEXT,
    p_schedule JSONB
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    e couple_calendar.events%ROWTYPE;
    l couple_calendar.event_source_links%ROWTYPE;
    source_version BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    digest TEXT;
    outcome TEXT;
    next_state TEXT;
    next_version BIGINT;
    next_event_version BIGINT;
    stored_type TEXT;
    timing JSONB := p_schedule;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL OR p_event IS NULL OR p_link IS NULL
        OR COALESCE(p_event_version, 0) < 1 OR COALESCE(p_link_version, 0) < 1
        OR COALESCE(p_source_version, 0) < 1
        OR COALESCE(p_action, '') NOT IN ('propose', 'apply', 'keep', 'confirm')
        OR (p_action = 'propose') <> (p_schedule IS NOT NULL)
        OR (p_schedule IS NOT NULL AND NOT app_internal.valid_calendar_schedule(p_schedule)) THEN
        RAISE EXCEPTION 'invalid linked time' USING ERRCODE = '22023';
    END IF;
    PERFORM app_internal.lock_calendar_write(p_hash, p_event, (SELECT source_resource_id
        FROM couple_calendar.event_source_links WHERE id = p_link AND event_id = p_event));
    SELECT * INTO e FROM couple_calendar.events WHERE id = p_event FOR UPDATE;
    PERFORM FROM account_platform.resources WHERE id = p_event FOR UPDATE;
    SELECT * INTO l FROM couple_calendar.event_source_links
    WHERE id = p_link AND event_id = p_event FOR UPDATE;
    IF NOT FOUND OR l.state NOT IN ('linked', 'pending_sync', 'conflict') THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    SELECT version INTO source_version FROM account_platform.resources
    WHERE id = l.source_resource_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash, l.source_resource_id) THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    IF p_action IN ('propose', 'confirm') THEN
        IF NOT app_internal.can_propose_calendar_source(p_hash, p_event, p_link) THEN
            RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
        END IF;
    ELSIF NOT app_internal.can_resolve_calendar_source(p_hash, p_event, p_link) THEN
        RAISE EXCEPTION 'calendar denied' USING ERRCODE = '42501';
    END IF;
    IF e.status NOT IN ('tentative', 'confirmed')
        OR EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id = p_event) THEN
        RAISE EXCEPTION 'calendar source schedule unavailable' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    digest := encode(sha256(convert_to(jsonb_build_array(p_event, p_link, p_event_version,
        p_link_version,
        p_source_version, p_action, p_schedule)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.source.schedule'
            OR prior.request_hash <> digest THEN
            RAISE EXCEPTION 'linked time replay mismatch' USING ERRCODE = '40001';
        END IF;
        SELECT event_type, source_revision INTO STRICT stored_type, next_version
            FROM app_internal.outbox
        WHERE actor_id = actor AND command_id = p_command AND source_module = 'M05'
            AND source_id = p_link;
        outcome := split_part(stored_type, '.', 4);
        next_state := CASE outcome WHEN 'conflict' THEN 'conflict'
            ELSE 'linked' END;
        SELECT version INTO next_event_version FROM couple_calendar.events
            WHERE id = p_event;
        RETURN jsonb_build_object('state', next_state, 'outcome', outcome, 'version', next_version,
            'eventVersion', next_event_version);
    END IF;
    IF l.version <> p_link_version OR source_version <> p_source_version
        OR l.source_module NOT IN ('M03', 'M04') OR l.scope <> 'event' THEN
        RAISE EXCEPTION 'linked source changed' USING ERRCODE = '40001';
    END IF;
    IF p_action = 'propose' THEN
        next_event_version := e.version;
        IF l.state = 'linked' AND l.confirmed_event_version = e.version
            AND p_event_version = e.version
            AND app_internal.can_manage_calendar_event(p_hash, p_event) THEN
            PERFORM set_config('app.calendar_skip_source_sync', p_link::TEXT, TRUE);
            next_event_version := app_internal.edit_calendar_event(p_hash, gen_random_uuid(),
                p_event, e.version,
                e.title, e.category, e.description, (timing->>0)::BOOLEAN, (timing->>1)::DATE, (
                timing->>2)::DATE,
                timing->>3, (timing->>4)::TIMESTAMP WITHOUT TIME ZONE, (timing->>5)::TIMESTAMPTZ, (
                timing->>6)::SMALLINT,
                (timing->>7)::TIMESTAMP WITHOUT TIME ZONE, (timing->>8)::TIMESTAMPTZ, (timing->>9)::SMALLINT,
                '{}'::JSONB);
            PERFORM set_config('app.calendar_skip_source_sync', '', TRUE);
            outcome := 'applied';
            next_state := 'linked';
            UPDATE couple_calendar.event_source_links SET state = 'linked', pending_schedule = NULL,
                proposed_source_version = NULL, confirmed_event_version = next_event_version,
                confirmed_source_version = source_version, version = version+1, updated_by = actor,
                updated_at = clock_timestamp()
            WHERE id = p_link RETURNING version INTO next_version;
        ELSE
            outcome := 'conflict';
            next_state := 'conflict';
            UPDATE couple_calendar.event_source_links SET state = 'conflict', pending_schedule =
                p_schedule,
                proposed_source_version = source_version, version = version+1, updated_by = actor,
                updated_at = clock_timestamp()
            WHERE id = p_link RETURNING version INTO next_version;
        END IF;
    ELSIF p_action = 'apply' THEN
        IF l.state <> 'conflict' OR l.pending_schedule IS NULL
            OR l.proposed_source_version IS DISTINCT FROM source_version
            OR e.version <> p_event_version THEN
            RAISE EXCEPTION 'linked source changed' USING ERRCODE = '40001';
        END IF;
        timing := l.pending_schedule;
        PERFORM set_config('app.calendar_skip_source_sync', p_link::TEXT, TRUE);
        next_event_version := app_internal.edit_calendar_event(p_hash, gen_random_uuid(), p_event, e.version,
            e.title, e.category, e.description, (timing->>0)::BOOLEAN, (timing->>1)::DATE, (timing
            ->>2)::DATE,
            timing->>3, (timing->>4)::TIMESTAMP WITHOUT TIME ZONE, (timing->>5)::TIMESTAMPTZ, (
            timing->>6)::SMALLINT,
            (timing->>7)::TIMESTAMP WITHOUT TIME ZONE, (timing->>8)::TIMESTAMPTZ, (timing->>9)::SMALLINT,
            '{}'::JSONB);
        PERFORM set_config('app.calendar_skip_source_sync', '', TRUE);
        outcome := 'applied';
        next_state := 'linked';
        UPDATE couple_calendar.event_source_links SET state = 'linked', pending_schedule = NULL,
            proposed_source_version = NULL, confirmed_event_version = next_event_version,
            confirmed_source_version = source_version, version = version+1, updated_by = actor,
            updated_at = clock_timestamp()
        WHERE id = p_link RETURNING version INTO next_version;
    ELSIF p_action = 'keep' THEN
        IF l.state NOT IN ('conflict', 'pending_sync') OR e.version <> p_event_version THEN
            RAISE EXCEPTION 'linked source changed' USING ERRCODE = '40001';
        END IF;
        outcome := 'kept';
        next_state := 'linked';
        next_event_version := e.version;
        UPDATE couple_calendar.event_source_links SET state = 'linked', pending_schedule = NULL,
            proposed_source_version = NULL, confirmed_event_version = e.version,
            confirmed_source_version = source_version, version = version+1, updated_by = actor,
            updated_at = clock_timestamp()
        WHERE id = p_link RETURNING version INTO next_version;
    ELSE
        IF l.state <> 'pending_sync' OR e.version <> p_event_version THEN
            RAISE EXCEPTION 'linked source changed' USING ERRCODE = '40001';
        END IF;
        outcome := 'confirmed';
        next_state := 'linked';
        next_event_version := e.version;
        UPDATE couple_calendar.event_source_links SET state = 'linked', pending_schedule = NULL,
            proposed_source_version = NULL, confirmed_event_version = e.version,
            confirmed_source_version = source_version, version = version+1, updated_by = actor,
            updated_at = clock_timestamp()
        WHERE id = p_link RETURNING version INTO next_version;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.source.schedule', digest, p_link);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.source.schedule.' || outcome,
        p_event);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', p_link, next_version,
        'calendar.source.schedule.' || outcome);
    RETURN jsonb_build_object('state', next_state, 'outcome', outcome, 'version', next_version,
        'eventVersion', next_event_version);
END
$$;

CREATE FUNCTION app_internal.unlink_calendar_source(
    p_hash TEXT,
    p_command UUID,
    p_link UUID,
    p_expected_version BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_hash);
    l couple_calendar.event_source_links%ROWTYPE;
    source account_platform.resources%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    IF actor IS NULL OR p_command IS NULL OR p_link IS NULL OR p_expected_version < 1 THEN
        RAISE EXCEPTION 'invalid calendar unlink' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO l FROM couple_calendar.event_source_links WHERE id = p_link FOR UPDATE;
    SELECT * INTO source FROM account_platform.resources WHERE id = l.source_resource_id FOR UPDATE;
    IF l.id IS NULL OR source.id IS NULL OR NOT (source.owner_id = actor
        OR EXISTS (
        SELECT FROM account_platform.resource_grants g WHERE g.resource_id = source.id
        AND g.grantee_id = actor AND g.role = 'editor' AND g.revoked_at IS NULL)) THEN
        RAISE EXCEPTION 'calendar unlink denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_link, p_expected_version)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M05' OR prior.action <> 'calendar.source.unlink'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'calendar unlink command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN p_expected_version+1;
    END IF;
    IF l.version <> p_expected_version OR l.state = 'unlinked' THEN
        RAISE EXCEPTION 'calendar unlink conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE couple_calendar.event_source_links SET state = 'unlinked', version = version+1,
        updated_at = clock_timestamp(), updated_by = actor
    WHERE id = p_link RETURNING version INTO l.version;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M05', 'calendar.source.unlink', fingerprint, p_link);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', 'calendar.source.unlink', l.event_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M05', p_link, l.version,
        'calendar.source.unlinked');
    RETURN l.version;
END
$$;

CREATE FUNCTION app_internal.unlink_calendar_source(
    p_hash TEXT,
    p_command UUID,
    p_event UUID,
    p_link UUID,
    p_expected_version BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
BEGIN
    PERFORM app_internal.lock_calendar_write($1, $3, (SELECT source_resource_id
        FROM couple_calendar.event_source_links WHERE event_id = $3
        AND id = $4));
    PERFORM FROM account_platform.resources WHERE id = p_event FOR UPDATE;
    PERFORM FROM couple_calendar.event_source_links l JOIN account_platform.resources s ON s.id = l.source_resource_id
    WHERE l.event_id = p_event AND l.id = p_link FOR UPDATE OF l, s;
    IF NOT FOUND OR NOT app_internal.can_unlink_event_source(p_hash, p_event, p_link) THEN
        RAISE EXCEPTION 'calendar unlink denied' USING ERRCODE = '42501';
    END IF;
    RETURN app_internal.unlink_calendar_source(p_hash, p_command, p_link, p_expected_version);
END
$_$;

CREATE FUNCTION app_internal.calendar_source_review(p_hash TEXT, p_event UUID, p_link UUID)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'state', l.state,
        'linkVersion', l.version,
        'eventVersion', e.version,
        'sourceVersion', s.version,
        'lastConfirmedEventVersion', l.confirmed_event_version,
        'lastConfirmedSourceVersion', l.confirmed_source_version,
        'proposal', CASE WHEN l.state = 'conflict' AND l.pending_schedule IS NOT NULL
        AND l.proposed_source_version = s.version THEN l.pending_schedule END,
        'proposalStale', l.pending_schedule IS NOT NULL AND l.proposed_source_version IS DISTINCT
        FROM s.version,
        'canResolve', app_internal.can_resolve_calendar_source(p_hash, p_event, p_link)
        AND e.status IN ('tentative', 'confirmed')
        AND NOT EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id = e.id)
        AND l.state IN ('conflict', 'pending_sync'),
        'canPropose', app_internal.can_propose_calendar_source(p_hash, p_event, p_link)
        AND e.status IN ('tentative', 'confirmed')
        AND NOT EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id = e.id)
    )
    FROM couple_calendar.event_source_links l
    JOIN account_platform.resources s ON s.id = l.source_resource_id
        AND s.deleted_at IS NULL
    JOIN couple_calendar.events e ON e.id = l.event_id
    JOIN account_platform.resources er ON er.id = e.id AND er.deleted_at IS NULL
    WHERE l.event_id = p_event AND l.id = p_link AND l.scope = 'event'
        AND l.state IN ('linked', 'pending_sync', 'conflict')
        AND l.source_module IN ('M03', 'M04') AND l.source_module = s.module
        AND app_internal.can_read_resource(p_hash, e.id)
        AND app_internal.can_read_resource(p_hash, l.source_resource_id)
$$;

CREATE FUNCTION app_internal.list_calendar_event_diary_links(p_hash TEXT, p_event UUID)
RETURNS TABLE(
    link_id UUID,
    entry_id UUID,
    title TEXT,
    event_date DATE,
    source_version BIGINT,
    link_version BIGINT,
    can_unlink BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT l.id, l.source_resource_id, visible.entry->>'title',
        (visible.entry->>'eventDate')::DATE, r.version, l.version,
        app_internal.can_unlink_event_source(p_hash, p_event, l.id)
    FROM couple_calendar.event_source_links l
    JOIN account_platform.resources r ON r.id = l.source_resource_id
        AND r.module = 'M01'
        AND r.kind = 'diary_entry' AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    CROSS JOIN LATERAL app_internal.browse_diary(p_hash, jsonb_build_object(
        'entryId', l.source_resource_id, 'status', 'active')) AS visible(entry)
    WHERE l.event_id = p_event AND l.source_module = 'M01'
        AND l.state IN ('linked', 'pending_sync', 'conflict')
        AND app_internal.can_read_resource(p_hash, p_event)
        AND visible.entry->>'id' = l.source_resource_id::TEXT
    ORDER BY l.created_at, l.id
$$;
