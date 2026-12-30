-- Special Moments / Letters

CREATE FUNCTION app_internal.cancel_letter(p_session TEXT, p_command UUID, p_id UUID)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.love_letters%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL THEN
        RAISE EXCEPTION 'invalid letter cancel' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'letter.cancel'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'letter command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO item FROM special_moments.love_letters WHERE id = p_id
        AND author_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF item.state IN ('delivered', 'processing') THEN
        RAISE EXCEPTION 'letter already delivered' USING ERRCODE = '23514';
    END IF;
    IF item.state <> 'cancelled' THEN
        UPDATE special_moments.love_letters
        SET state = 'cancelled', cancelled_at = clock_timestamp(), version = version+1, updated_at =
            clock_timestamp()
        WHERE id = p_id;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'letter.cancel', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'letter.cancel', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.create_letter(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_body TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 200
        OR p_body IS NULL OR length(p_body) > 30000 THEN
        RAISE EXCEPTION 'invalid letter' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title), p_body)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'letter.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'letter command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (p_id, 'M08', 'letter', actor, 'standard');
    INSERT INTO special_moments.love_letters(id, author_id, title, state)
    VALUES (p_id, actor, btrim(p_title), 'draft');
    INSERT INTO special_moments.letter_revisions(letter_id, revision, title, body, created_by)
    VALUES (p_id, 1, btrim(p_title), p_body, actor);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'letter.create', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'letter.create', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.guard_delivered_letter()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF OLD.state = 'delivered' THEN
        RAISE EXCEPTION 'delivered letter is immutable' USING ERRCODE = '23514';
    END IF;
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'retain delivered letter history' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.guard_letter_revision()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    letter_state TEXT;
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'letter revisions are immutable' USING ERRCODE = '23514';
    END IF;
    IF TG_OP = 'UPDATE' THEN
        RAISE EXCEPTION 'letter revisions are immutable' USING ERRCODE = '23514';
    END IF;
    SELECT state INTO letter_state FROM special_moments.love_letters
        WHERE id = NEW.letter_id;
    IF letter_state = 'delivered' THEN
        RAISE EXCEPTION 'delivered letter revision is frozen' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.list_letters(p_session TEXT)
RETURNS TABLE(
    id UUID,
    role TEXT,
    title TEXT,
    body TEXT,
    state TEXT,
    recipient_id UUID,
    author_id UUID,
    scheduled_at TIMESTAMP WITH TIME ZONE,
    delivered_at TIMESTAMP WITH TIME ZONE,
    opened_at TIMESTAMP WITH TIME ZONE,
    revision BIGINT,
    version BIGINT,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT l.id, 'author'::TEXT, l.title,
        (SELECT r.body FROM special_moments.letter_revisions r WHERE r.letter_id = l.id
        ORDER BY r.revision DESC LIMIT 1),
        l.state, l.recipient_id, l.author_id, l.scheduled_at, l.delivered_at, NULL::TIMESTAMPTZ,
        (SELECT max(r.revision) FROM special_moments.letter_revisions r
        WHERE r.letter_id = l.id), l.version, l.created_at
    FROM special_moments.love_letters l
    JOIN account_platform.resources res ON res.id = l.id AND res.deleted_at IS NULL
    WHERE l.author_id = app_internal.session_actor(p_session)
    UNION ALL
    SELECT l.id, 'recipient'::TEXT, l.title,
        (SELECT r.body FROM special_moments.letter_revisions r
        WHERE r.letter_id = l.id AND r.revision = l.delivered_revision),
        l.state, l.recipient_id, l.author_id, l.scheduled_at, l.delivered_at, rs.opened_at,
        l.delivered_revision, l.version, l.created_at
    FROM special_moments.love_letters l
    JOIN special_moments.letter_recipient_state rs ON rs.letter_id = l.id
        AND rs.recipient_id = app_internal.session_actor(p_session)
        AND rs.archived_at IS NULL
    JOIN account_platform.resources res ON res.id = l.id AND res.deleted_at IS NULL
    WHERE l.recipient_id = app_internal.session_actor(p_session) AND l.state = 'delivered'
        AND app_internal.can_read_resource(p_session, l.id)
    ORDER BY created_at DESC, id
$$;

CREATE FUNCTION app_internal.m08_deliver_letter(p_id UUID, p_version BIGINT, p_event UUID)
RETURNS TEXT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    item special_moments.love_letters%ROWTYPE;
    revision BIGINT;
    action_id UUID := p_event;
BEGIN
    SELECT * INTO item FROM special_moments.love_letters WHERE id = p_id FOR UPDATE;
    IF NOT FOUND OR item.state <> 'scheduled' OR item.version <> p_version
        OR item.cancelled_at IS NOT NULL THEN
        RETURN 'obsolete';
    END IF;
    IF item.scheduled_at > app_internal.m08_now() THEN
        RETURN 'later';
    END IF;
    IF NOT app_internal.m08_lock_pair(item.space_id)
        OR app_internal.m08_member_space(item.author_id, item.recipient_id) IS DISTINCT
        FROM item.space_id
    THEN
        RETURN 'paused';
    END IF;
    PERFORM FROM account_platform.resources WHERE id = p_id AND owner_id = item.author_id
        AND deleted_at IS NULL AND module = 'M08' AND kind = 'letter' FOR UPDATE;
    IF NOT FOUND OR EXISTS (SELECT FROM account_platform.resource_grants
        WHERE resource_id = p_id AND revoked_at IS NOT NULL) THEN
        RETURN 'obsolete';
    END IF;
    SELECT r.revision INTO revision FROM special_moments.letter_revisions r
    WHERE r.letter_id = p_id ORDER BY r.revision DESC LIMIT 1;
    UPDATE special_moments.love_letters SET state = 'processing' WHERE id = p_id;
    UPDATE special_moments.love_letters SET state = 'delivered', delivered_at = app_internal.m08_now
        (),
        delivered_revision = revision, version = version+1, updated_at = app_internal.m08_now()
        WHERE id = p_id;
    INSERT INTO special_moments.letter_recipient_state(letter_id, recipient_id)
    VALUES (item.id, item.recipient_id) ON CONFLICT DO NOTHING;
    INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id, space_id,
        role)
    VALUES (gen_random_uuid(), item.id, item.author_id, item.recipient_id, item.space_id, 'viewer')
    ON CONFLICT (resource_id, grantee_id, space_id) WHERE revoked_at IS NULL DO NOTHING;
    UPDATE account_platform.resources SET version = version+1 WHERE id = item.id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (item.author_id, action_id, 'M08', 'letter.deliver',
        encode(sha256(convert_to(item.id::TEXT || ':' || revision::TEXT, 'UTF8')), 'hex'), item.id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), item.author_id, action_id, 'M08', 'letter.deliver', item.id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), item.author_id, action_id, 'M08', item.id, revision,
        'letter.delivered');
    RETURN 'delivered';
END
$$;

CREATE FUNCTION app_internal.m08_enqueue_letter()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type, available_at)
    SELECT gen_random_uuid(), NEW.actor_id, NEW.command_id, 'M08', l.id, l.version, 'letter.due', l.scheduled_at
    FROM special_moments.love_letters l
    WHERE l.id = NEW.result_ref AND l.author_id = NEW.actor_id AND l.state = 'scheduled'
    ON CONFLICT (source_module, source_id, source_revision, event_type) DO NOTHING;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.m08_letter_action(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_action TEXT,
    p_recipient UUID,
    p_version BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session);
    item special_moments.love_letters;
    prior app_internal.command_receipts;
    fingerprint TEXT;
    target UUID;
    result TEXT;
BEGIN
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_action IS NULL
        OR p_action NOT IN ('send', 'retry', 'archive', 'unschedule')
        OR p_version IS NULL THEN
        RAISE EXCEPTION 'invalid letter action' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, p_action, p_recipient, p_version)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO item FROM special_moments.love_letters WHERE id = p_id FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session, p_id)
        OR (p_action = 'archive' AND (item.recipient_id IS DISTINCT
        FROM actor OR item.state <> 'delivered'))
        OR (p_action <> 'archive' AND item.author_id <> actor) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'letter.' || p_action
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object('id', p_id, 'state', item.state, 'replay', TRUE);
    END IF;
    IF item.version <> p_version THEN
        RAISE EXCEPTION 'stale' USING ERRCODE = '40001';
    END IF;
    IF p_action = 'archive' THEN
        UPDATE special_moments.letter_recipient_state SET archived_at = COALESCE(archived_at,
            clock_timestamp())
        WHERE letter_id = p_id AND recipient_id = actor;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    ELSIF p_action = 'unschedule' THEN
        IF item.state <> 'scheduled' OR item.scheduled_at <= app_internal.m08_now()
            OR app_internal.lock_active_space_write(p_session, item.space_id) IS DISTINCT
            FROM actor
            OR app_internal.m08_member_space(actor, item.recipient_id) IS DISTINCT
            FROM item.space_id THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        UPDATE special_moments.love_letters SET state = 'draft', scheduled_at = NULL, timezone =
            NULL,
            recipient_id = NULL, space_id = NULL, version = version+1, updated_at = clock_timestamp()
            WHERE id = p_id;
    ELSE
        IF p_action = 'retry' THEN
            IF item.state <> 'failed' THEN
                RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
            END IF;
            p_recipient := item.recipient_id;
        ELSIF item.state <> 'draft' THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        target := app_internal.m08_member_space(actor, p_recipient);
        IF target IS NULL OR (p_action = 'retry' AND target IS DISTINCT
            FROM item.space_id)
            OR app_internal.lock_active_space_write(p_session, target) IS DISTINCT
            FROM actor THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        UPDATE special_moments.love_letters SET recipient_id = p_recipient, space_id = target,
            scheduled_at = app_internal.m08_now(), timezone = 'UTC', state = 'scheduled',
            version = version+1, updated_at = clock_timestamp() WHERE id = p_id;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'letter.' || p_action, fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'letter.' || p_action, p_id);
    IF p_action IN ('send', 'retry') THEN
        PERFORM app_internal.m08_run_letters(actor, p_id);
    END IF;
    SELECT state INTO result FROM special_moments.love_letters WHERE id = p_id;
    RETURN jsonb_build_object('id', p_id, 'state', result);
END
$$;

CREATE FUNCTION app_internal.m08_letter_body_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NEW.state = 'scheduled' AND COALESCE((SELECT body FROM special_moments.letter_revisions
        WHERE letter_id = NEW.id ORDER BY revision DESC LIMIT 1), '') !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'missing letter body' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.m08_letter_notices()
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    job record;
    sent INTEGER := 0;
    v_quiet BOOLEAN;
    v_enabled BOOLEAN;
    v_type_ok BOOLEAN;
    v_space_ok BOOLEAN;
BEGIN
    FOR job IN
    SELECT o.event_id, o.source_id, l.space_id, l.recipient_id, l.delivered_revision, o.source_revision
    FROM app_internal.outbox o
    JOIN special_moments.love_letters l ON l.id = o.source_id
    WHERE o.source_module = 'M08' AND o.event_type = 'letter.delivered'
        AND o.completed_at IS NULL
        AND o.available_at <= app_internal.m08_now() AND l.state = 'delivered'
    ORDER BY o.available_at, o.event_id
    LIMIT 50
    FOR UPDATE OF o SKIP LOCKED
    LOOP
        BEGIN
            IF job.source_revision = job.delivered_revision AND app_internal.m08_lock_pair(job.space_id)
                AND EXISTS (
                SELECT 1 FROM account_platform.resource_grants g
                JOIN account_platform.resources r ON r.id = g.resource_id
                AND r.deleted_at IS NULL
                WHERE g.resource_id = job.source_id AND g.grantee_id = job.recipient_id
                AND g.space_id = job.space_id AND g.revoked_at IS NULL
                FOR SHARE OF g, r
            ) THEN
                SELECT COALESCE(p.enabled, TRUE),
                    p.type_preferences->'m08_letter_delivered' IS DISTINCT
                    FROM 'false'::JSONB,
                    p.type_preferences->'space' IS DISTINCT FROM 'false'::JSONB
                INTO v_enabled, v_type_ok, v_space_ok
                FROM (SELECT 1) one
                LEFT JOIN account_platform.notification_preferences p ON p.account_id = job.recipient_id;
                IF COALESCE(v_enabled, TRUE) AND COALESCE(v_type_ok, TRUE)
                    AND COALESCE(v_space_ok, TRUE) THEN
                    v_quiet := app_internal.m09_is_quiet_hours(job.recipient_id, app_internal.m08_now
                        ());
                    INSERT INTO account_platform.notifications(
                        recipient_id, space_id, notification_type, source_module, source_id,
                        title_key, body_key, link_href, priority, is_essential, dedup_key
                    )
                    VALUES (
                        job.recipient_id, job.space_id, 'm08_letter_delivered', 'M08', job.source_id,
                        'Bạn có thư mới',
                        CASE WHEN v_quiet THEN 'quiet.recorded' END,
                        '/special-moments/letters/' || job.source_id,
                        CASE WHEN v_quiet THEN 'low' ELSE 'normal' END,
                        FALSE,
                        'm08:letter:' || job.source_id
                    )
                    ON CONFLICT DO NOTHING;
                    IF FOUND THEN
                        sent := sent + 1;
                    END IF;
                END IF;
            END IF;
            UPDATE app_internal.outbox SET completed_at = clock_timestamp(), attempts = attempts + 1
            WHERE event_id = job.event_id;
        EXCEPTION
            WHEN OTHERS THEN
                UPDATE app_internal.outbox SET attempts = attempts + 1, available_at =
                    clock_timestamp() + INTERVAL '1 minute'
                WHERE event_id = job.event_id;
            END;
        END LOOP;
        RETURN sent;
    END
$$;

CREATE FUNCTION app_internal.m08_mailbox(h TEXT)
RETURNS TABLE(
    id UUID,
    role TEXT,
    title TEXT,
    body TEXT,
    state TEXT,
    recipient_id UUID,
    author_id UUID,
    scheduled_at TIMESTAMP WITH TIME ZONE,
    timezone TEXT,
    delivered_at TIMESTAMP WITH TIME ZONE,
    opened_at TIMESTAMP WITH TIME ZONE,
    archived_at TIMESTAMP WITH TIME ZONE,
    revision BIGINT,
    version BIGINT,
    created_at TIMESTAMP WITH TIME ZONE,
    previous_id UUID,
    anniversary_id UUID
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH me AS (SELECT app_internal.session_actor(h) actor)
    SELECT l.id, CASE WHEN l.author_id = me.actor THEN 'author' ELSE 'recipient' END,
        r.title, CASE WHEN l.author_id = me.actor THEN r.body END, l.state, l.recipient_id, l.author_id,
        l.scheduled_at, l.timezone, l.delivered_at, s.opened_at, s.archived_at, r.revision, l.version,
        l.created_at,
        CASE WHEN app_internal.can_read_resource(h, l.previous_id) THEN l.previous_id END, a.id
    FROM me CROSS JOIN special_moments.love_letters l
    JOIN LATERAL (SELECT v.title, v.body, v.revision FROM special_moments.letter_revisions v
        WHERE v.letter_id = l.id AND (l.delivered_revision IS NULL
        OR v.revision = l.delivered_revision)
        ORDER BY v.revision DESC LIMIT 1) r ON TRUE
    LEFT JOIN special_moments.letter_recipient_state s ON s.letter_id = l.id
        AND s.recipient_id = me.actor
    LEFT JOIN app_internal.list_anniversaries(h) a ON a.id = l.anniversary_id
    WHERE (l.author_id = me.actor OR (l.recipient_id = me.actor AND l.state = 'delivered'
        AND s.letter_id IS NOT NULL))
        AND app_internal.can_read_resource(h, l.id)
    ORDER BY l.created_at DESC, l.id
$$;

CREATE FUNCTION app_internal.m08_read_mail(h TEXT, cmd UUID, p_id UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    result JSONB;
BEGIN
    result := app_internal.open_letter(h, cmd, p_id);
    RETURN result || jsonb_build_object('sources', app_internal.m08_story_links(h, p_id));
END
$$;

CREATE FUNCTION app_internal.m08_run_letters(
    p_author UUID DEFAULT NULL::UUID,
    p_only UUID DEFAULT NULL::UUID
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    job record;
    outcome TEXT;
    ids UUID[] := '{}';
    paused INTEGER := 0;
    failed INTEGER := 0;
BEGIN
    FOR job IN SELECT o.* FROM app_internal.outbox o
    JOIN special_moments.love_letters l ON l.id = o.source_id
    WHERE o.source_module = 'M08' AND o.event_type = 'letter.due' AND o.completed_at IS NULL
        AND (p_author IS NULL OR l.author_id = p_author) AND (p_only IS NULL
        OR l.id = p_only)
        AND (l.scheduled_at <= app_internal.m08_now() OR l.state <> 'scheduled'
        OR l.version <> o.source_revision)
    ORDER BY o.available_at, o.event_id LIMIT 50 FOR UPDATE OF o SKIP LOCKED
    LOOP
        BEGIN
            outcome := app_internal.m08_deliver_letter(job.source_id, job.source_revision, job.event_id);
        EXCEPTION
            WHEN OTHERS THEN
                -- Roll back the whole business operation. Do not persist error text.
                UPDATE special_moments.love_letters SET state = 'failed', updated_at =
                    clock_timestamp()
                WHERE id = job.source_id AND state = 'scheduled' AND version = job.source_revision;
                outcome := 'failed';
                failed := failed+1;
            END;
            IF outcome = 'delivered' THEN
                ids := array_append(ids, job.source_id);
            ELSIF outcome = 'paused' THEN
                paused := paused+1;
            END IF;
            IF outcome <> 'later' THEN
                UPDATE app_internal.outbox SET completed_at = clock_timestamp(), attempts = attempts
                    +1
                WHERE event_id = job.event_id;
            END IF;
        END LOOP;
        RETURN jsonb_build_object('delivered', ids, 'delivered_count', cardinality(ids),
            'paused', (SELECT count(*) FROM special_moments.love_letters l
            WHERE l.state = 'scheduled'
            AND (p_author IS NULL OR l.author_id = p_author) AND l.scheduled_at <= app_internal.m08_now
            ()
            AND app_internal.m08_reveal_policy(l.space_id) <> 'Allowed'), 'failed', failed);
    END
$$;

CREATE FUNCTION app_internal.m08_schedule_letter(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_recipient UUID,
    p_scheduled_at TIMESTAMP WITH TIME ZONE,
    p_timezone TEXT,
    p_version BIGINT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.love_letters%ROWTYPE;
    pair record;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_recipient IS NULL
        OR p_recipient = actor
        OR p_scheduled_at IS NULL OR NOT isfinite(p_scheduled_at) OR p_version IS NULL
        OR p_timezone IS NULL OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names
        WHERE name = p_timezone) THEN
        RAISE EXCEPTION 'invalid letter schedule' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, p_recipient,
        extract(epoch FROM p_scheduled_at), p_timezone, p_version)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'letter.schedule'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'letter command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO item FROM special_moments.love_letters WHERE id = p_id
        AND author_id = actor FOR UPDATE;
    IF NOT FOUND OR item.state <> 'draft' THEN
        RAISE EXCEPTION 'letter not schedulable' USING ERRCODE = '42501';
    END IF;
    IF item.version <> p_version THEN
        RAISE EXCEPTION 'stale' USING ERRCODE = '40001';
    END IF;
    IF p_scheduled_at <= app_internal.m08_now() THEN
        RAISE EXCEPTION 'invalid time' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO pair FROM app_internal.m08_partner(actor);
    IF NOT FOUND OR pair.partner_id <> p_recipient OR
    app_internal.lock_active_space_write(p_session, pair.space_id) IS DISTINCT
        FROM actor THEN
        RAISE EXCEPTION 'letter recipient denied' USING ERRCODE = '42501';
    END IF;
    UPDATE special_moments.love_letters
    SET recipient_id = p_recipient, space_id = pair.space_id, scheduled_at = p_scheduled_at,
        timezone = p_timezone,
        state = 'scheduled', version = version+1, updated_at = clock_timestamp()
    WHERE id = p_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'letter.schedule', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'letter.schedule', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.open_letter(p_session TEXT, p_command UUID, p_id UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.love_letters%ROWTYPE;
    rev special_moments.letter_revisions%ROWTYPE;
    opened TIMESTAMPTZ;
    result JSONB;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL THEN
        RAISE EXCEPTION 'invalid letter open' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, 'open')::TEXT, 'UTF8')), 'hex');
    PERFORM FROM account_platform.resource_grants g
    JOIN account_platform.resources r ON r.id = g.resource_id AND r.deleted_at IS NULL
    WHERE g.resource_id = p_id AND g.grantee_id = actor AND g.revoked_at IS NULL
        AND app_internal.m08_reveal_policy(g.space_id) = 'Allowed' FOR SHARE OF g, r;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session, p_id) THEN
        RAISE EXCEPTION 'letter denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'letter.open' OR prior.request_hash <>
            fingerprint THEN
            RAISE EXCEPTION 'letter command conflict' USING ERRCODE = '40001';
        END IF;
        SELECT jsonb_build_object('id', l.id, 'title', r.title, 'body', r.body,
            'delivered_at', l.delivered_at, 'opened_at', rs.opened_at, 'revision', l.delivered_revision)
            INTO result
        FROM special_moments.love_letters l
        JOIN special_moments.letter_revisions r ON r.letter_id = l.id
            AND r.revision = l.delivered_revision
        LEFT JOIN special_moments.letter_recipient_state rs ON rs.letter_id = l.id
            AND rs.recipient_id = actor
        WHERE l.id = p_id AND l.recipient_id = actor;
        IF result IS NULL THEN
            RAISE EXCEPTION 'letter denied' USING ERRCODE = '42501';
        END IF;
        RETURN result;
    END IF;
    SELECT * INTO item FROM special_moments.love_letters WHERE id = p_id
        AND recipient_id = actor
        AND state = 'delivered' FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session, p_id) THEN
        RAISE EXCEPTION 'letter denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO rev FROM special_moments.letter_revisions WHERE letter_id = p_id
        AND revision = item.delivered_revision;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'letter revision missing' USING ERRCODE = '23514';
    END IF;
    INSERT INTO special_moments.letter_recipient_state(letter_id, recipient_id)
    VALUES (p_id, actor) ON CONFLICT DO NOTHING;
    UPDATE special_moments.letter_recipient_state
    SET opened_at = COALESCE(opened_at, statement_timestamp())
    WHERE letter_id = p_id AND recipient_id = actor RETURNING opened_at INTO opened;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'letter.open', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'letter.open', p_id);
    RETURN jsonb_build_object('id', item.id, 'title', rev.title, 'body', rev.body,
        'delivered_at', item.delivered_at, 'opened_at', opened, 'revision', item.delivered_revision);
END
$$;

CREATE FUNCTION app_internal.process_due_letters(p_session TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session);
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    RETURN app_internal.m08_run_letters(actor);
END
$$;

CREATE FUNCTION app_internal.schedule_letter(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_recipient UUID,
    p_scheduled_at TIMESTAMP WITH TIME ZONE,
    p_timezone TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.love_letters%ROWTYPE;
    pair record;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_recipient IS NULL
        OR p_recipient = actor
        OR p_scheduled_at IS NULL OR NOT isfinite(p_scheduled_at) OR p_scheduled_at <=
        clock_timestamp()
        OR p_timezone IS NULL OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names
        WHERE name = p_timezone) THEN
        RAISE EXCEPTION 'invalid letter schedule' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, p_recipient,
        extract(epoch FROM p_scheduled_at), p_timezone)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'letter.schedule'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'letter command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO item FROM special_moments.love_letters WHERE id = p_id
        AND author_id = actor FOR UPDATE;
    IF NOT FOUND OR item.state <> 'draft' THEN
        RAISE EXCEPTION 'letter not schedulable' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO pair FROM app_internal.m08_partner(actor);
    IF NOT FOUND OR pair.partner_id <> p_recipient THEN
        RAISE EXCEPTION 'letter recipient denied' USING ERRCODE = '42501';
    END IF;
    UPDATE special_moments.love_letters
    SET recipient_id = p_recipient, space_id = pair.space_id, scheduled_at = p_scheduled_at,
        timezone = p_timezone,
        state = 'scheduled', version = version+1, updated_at = clock_timestamp()
    WHERE id = p_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'letter.schedule', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'letter.schedule', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.update_letter(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_body TEXT,
    p_expected_version BIGINT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.love_letters%ROWTYPE;
    next_revision BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_expected_version IS NULL
        OR p_expected_version < 1
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 200
        OR p_body IS NULL OR length(p_body) > 30000 THEN
        RAISE EXCEPTION 'invalid letter update' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title), p_body,
        p_expected_version)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'letter.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'letter command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO item FROM special_moments.love_letters WHERE id = p_id
        AND author_id = actor FOR UPDATE;
    IF NOT FOUND OR item.state <> 'draft' THEN
        RAISE EXCEPTION 'letter not editable' USING ERRCODE = '42501';
    END IF;
    IF item.version <> p_expected_version THEN
        RAISE EXCEPTION 'letter conflict' USING ERRCODE = '40001';
    END IF;
    SELECT COALESCE(max(revision), 0)+1 INTO next_revision FROM special_moments.letter_revisions
        WHERE letter_id = p_id;
    INSERT INTO special_moments.letter_revisions(letter_id, revision, title, body, created_by)
    VALUES (p_id, next_revision, btrim(p_title), p_body, actor);
    UPDATE special_moments.love_letters
    SET title = btrim(p_title), version = version+1, updated_at = clock_timestamp()
        WHERE id = p_id;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'letter.update', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'letter.update', p_id);
    RETURN p_id;
END
$$;
