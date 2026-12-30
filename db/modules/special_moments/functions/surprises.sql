-- Special Moments / Surprises

CREATE FUNCTION app_internal.cancel_secret_surprise(p_session_hash TEXT, p_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    item special_moments.secret_surprises;
BEGIN
    SELECT * INTO item FROM special_moments.secret_surprises WHERE id = p_id
        AND owner_id = app_internal.session_actor(p_session_hash) FOR UPDATE;
    IF NOT FOUND OR item.state = 'revealed' THEN
        RETURN FALSE;
    END IF;
    IF item.state = 'cancelled' THEN
        RETURN TRUE;
    END IF;
    PERFORM app_internal.m08_surprise_action(p_session_hash, gen_random_uuid(), p_id, item.version,
        'cancel');
    RETURN TRUE;
END
$$;

CREATE FUNCTION app_internal.m08_surprise_inbox(h TEXT)
RETURNS SETOF JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    obj UUID;
    item special_moments.secret_surprises;
    shown record;
BEGIN
    IF actor IS NULL THEN
        RETURN;
    END IF;
    FOR obj IN SELECT s.id FROM special_moments.secret_surprises s
    WHERE s.owner_id = actor OR (s.recipient_id = actor AND (s.state = 'revealed'
        OR (s.state = 'scheduled' AND (s.reveal_mode = 'teaser' OR s.reveal_at <= app_internal.m08_now
        ()))))
    ORDER BY s.id
    LOOP
        SELECT * INTO shown FROM app_internal.read_secret_surprise(h, obj);
        IF NOT FOUND THEN
            CONTINUE;
        END IF;
        SELECT * INTO item FROM special_moments.secret_surprises WHERE id = obj;
        IF actor = item.owner_id THEN
            RETURN NEXT jsonb_build_object('id', obj, 'owner', TRUE, 'title', item.title, 'state',
                item.state,
                'version', item.version, 'content', item.content, 'notes', item.private_notes,
                'mode', item.reveal_mode, 'teaser_text', item.teaser_text, 'reveal_at', item.reveal_at,
                'timezone', item.reveal_timezone, 'archived', item.archived_at IS NOT NULL,
                'anniversary_id', CASE WHEN shown.anniversary_date IS NOT NULL THEN item.anniversary_id
                END,
                'sources', app_internal.m08_story_links(h, obj));
        ELSIF shown.state = 'scheduled' THEN
            RETURN NEXT jsonb_build_object('id', obj, 'state', 'scheduled', 'mode', 'teaser',
                'teaser_text', shown.teaser_text);
        ELSE
            RETURN NEXT jsonb_build_object('id', obj, 'title', shown.title, 'state', shown.state,
                'revealed_at', shown.revealed_at, 'opened', shown.opened, 'sources', NULL,
                'archived', item.recipient_archived_at IS NOT NULL);
        END IF;
    END LOOP;
END
$$;

CREATE FUNCTION app_internal.m08_enqueue_surprise()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type, available_at)
    SELECT gen_random_uuid(), NEW.actor_id, NEW.command_id, 'M08', l.id, l.version, 'surprise.due',
        l.reveal_at
    FROM special_moments.secret_surprises l
    WHERE l.id = NEW.result_ref AND l.owner_id = NEW.actor_id AND l.state = 'scheduled'
    ON CONFLICT (source_module, source_id, source_revision, event_type) DO NOTHING;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.m08_plan_surprise(
    h TEXT,
    cmd UUID,
    p_id UUID,
    v BIGINT,
    p_state TEXT,
    subject TEXT,
    message TEXT,
    notes TEXT,
    recipient UUID,
    anniversary UUID,
    due TIMESTAMP WITH TIME ZONE,
    ZONE TEXT,
    mode TEXT,
    teaser TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts;
    item special_moments.secret_surprises;
    fingerprint TEXT;
BEGIN
    IF actor IS NULL OR cmd IS NULL OR p_id IS NULL OR v IS NULL OR v < 0
        OR p_state IS NULL
        OR p_state NOT IN ('draft', 'preparing', 'scheduled') OR recipient IS NULL
        OR subject IS NULL OR length(btrim(subject)) NOT BETWEEN 1
        AND 160
        OR message IS NULL OR length(message) > 12000 OR notes IS NULL
        OR length(notes) > 12000
        OR mode IS NULL OR mode NOT IN ('secret', 'teaser')
        OR (mode = 'secret' AND teaser IS NOT NULL)
        OR (mode = 'teaser' AND (teaser IS NULL OR length(btrim(teaser)) NOT BETWEEN 1
        AND 240))
        OR (p_state = 'scheduled' AND (due IS NULL OR message !~ '[^[:space:]]'))
        OR (due IS NOT NULL AND (NOT isfinite(due) OR NOT EXISTS (
        SELECT FROM pg_timezone_names WHERE name = ZONE))) THEN
        RAISE EXCEPTION 'invalid plan' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || cmd::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, v, p_state, subject, message,
        notes,
        recipient, anniversary, extract(epoch FROM due), ZONE, mode, teaser)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'surprise.plan'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF v > 0 THEN
        SELECT * INTO item FROM special_moments.secret_surprises WHERE id = p_id
            AND owner_id = actor FOR UPDATE;
        IF NOT FOUND OR NOT app_internal.can_read_resource(h, p_id) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        IF item.version <> v OR item.state NOT IN ('draft', 'preparing', 'scheduled')
            OR (item.state = 'scheduled' AND item.reveal_at <= app_internal.m08_now()) THEN
            RAISE EXCEPTION 'stale' USING ERRCODE = '40001';
        END IF;
    END IF;
    target := app_internal.m08_member_space(actor, recipient);
    IF target IS NULL OR (v > 0 AND (target <> item.space_id OR recipient <> item.recipient_id))
        OR app_internal.lock_active_space_write(h, target) IS DISTINCT
        FROM actor
        OR (anniversary IS NOT NULL AND NOT EXISTS (
        SELECT FROM app_internal.list_anniversaries(h) WHERE id = anniversary)) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_state = 'scheduled' AND due <= app_internal.m08_now() THEN
        RAISE EXCEPTION 'invalid time' USING ERRCODE = '22023';
    END IF;
    IF v = 0 THEN
        INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
        VALUES (p_id, 'M08', 'surprise', actor, 'standard');
        INSERT INTO special_moments.secret_surprises(id, owner_id, recipient_id, space_id,
            anniversary_id,
            title, content, private_notes, reveal_at, reveal_timezone, reveal_mode, teaser_text,
            state)
        VALUES (p_id, actor, recipient, target, anniversary, btrim(subject), message, notes, due,
            ZONE, mode, teaser, p_state);
    ELSE
        UPDATE special_moments.secret_surprises SET title = btrim(subject), content = message,
            private_notes = notes,
            anniversary_id = anniversary, reveal_at = due, reveal_timezone = ZONE, reveal_mode =
            mode, teaser_text = teaser,
            state = p_state, version = version+1, updated_at = clock_timestamp()
            WHERE id = p_id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = p_id;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M08', 'surprise.plan', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, cmd, 'surprise.plan', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.m08_run_surprises()
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    job record;
    sent INTEGER := 0;
BEGIN
    FOR job IN SELECT o.* FROM app_internal.outbox o
    JOIN special_moments.secret_surprises s ON s.id = o.source_id
    WHERE o.source_module = 'M08' AND o.event_type = 'surprise.due'
        AND o.completed_at IS NULL
        AND ((o.available_at <= app_internal.m08_now() AND s.reveal_at <= app_internal.m08_now())
        OR s.state <> 'scheduled' OR s.version <> o.source_revision)
    ORDER BY o.available_at, o.event_id LIMIT 50 FOR UPDATE OF o SKIP LOCKED
    LOOP
        BEGIN
            IF app_internal.m08_reveal_due(job.source_id, job.source_revision) THEN
                sent := sent+1;
            END IF;
            UPDATE app_internal.outbox SET completed_at = clock_timestamp(), attempts = attempts+1
            WHERE event_id = job.event_id;
        EXCEPTION
            WHEN OTHERS THEN
                UPDATE app_internal.outbox SET attempts = attempts+1, available_at = app_internal.m08_now
                    ()+INTERVAL '1 minute'
                WHERE event_id = job.event_id;
            END;
        END LOOP;
        RETURN sent;
    END
$$;

CREATE FUNCTION app_internal.m08_surprise_action(
    h TEXT,
    cmd UUID,
    p_id UUID,
    v BIGINT,
    op TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    prior app_internal.command_receipts;
    item special_moments.secret_surprises;
    fingerprint TEXT;
BEGIN
    IF actor IS NULL OR cmd IS NULL OR p_id IS NULL OR op IS NULL OR op NOT IN ('open', 'archive',
        'cancel')
        OR (op = 'cancel' AND v IS NULL) THEN
        RAISE EXCEPTION 'invalid input' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || cmd::TEXT, 0));
    SELECT * INTO item FROM special_moments.secret_surprises WHERE id = p_id FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(h, p_id)
        OR (op = 'cancel' AND item.owner_id <> actor)
        OR (op = 'open' AND item.recipient_id <> actor) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF actor <> item.owner_id THEN
        IF actor <> item.recipient_id OR item.state <> 'revealed' OR NOT app_internal.m08_lock_pair(
            item.space_id)
        THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        PERFORM FROM account_platform.resource_grants g
        JOIN account_platform.resources r ON r.id = g.resource_id AND r.deleted_at IS NULL
        WHERE g.resource_id = p_id AND g.grantee_id = actor AND g.space_id = item.space_id
            AND g.revoked_at IS NULL FOR SHARE OF g, r;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, v, op)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'surprise.' || op
            OR prior.request_hash <> fingerprint
        THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        RETURN p_id;
    END IF;
    IF op = 'cancel' THEN
        IF item.version <> v OR item.state NOT IN ('draft', 'preparing', 'scheduled') THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        UPDATE special_moments.secret_surprises SET state = 'cancelled', cancelled_at =
            clock_timestamp(),
            version = version+1, updated_at = clock_timestamp() WHERE id = p_id;
    ELSIF op = 'open' THEN
        UPDATE special_moments.secret_surprises SET opened_at = COALESCE(opened_at, app_internal.m08_now
            ()) WHERE id = p_id;
    ELSIF item.state NOT IN ('revealed', 'cancelled') THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    ELSIF actor = item.owner_id THEN
        UPDATE special_moments.secret_surprises SET archived_at = COALESCE(archived_at,
            clock_timestamp()) WHERE id = p_id;
    ELSE
        UPDATE special_moments.secret_surprises SET recipient_archived_at = COALESCE(
            recipient_archived_at, clock_timestamp())
        WHERE id = p_id;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M08', 'surprise.' || op, fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, cmd, 'surprise.' || op, p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.m08_surprise_notices()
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
    SELECT o.event_id, o.source_id, l.space_id, l.recipient_id, l.version, o.source_revision
    FROM app_internal.outbox o
    JOIN special_moments.secret_surprises l ON l.id = o.source_id
    WHERE o.source_module = 'M08' AND o.event_type = 'surprise.revealed'
        AND o.completed_at IS NULL
        AND o.available_at <= app_internal.m08_now() AND l.state = 'revealed'
    ORDER BY o.available_at, o.event_id
    LIMIT 50
    FOR UPDATE OF o SKIP LOCKED
    LOOP
        BEGIN
            IF job.source_revision = job.version AND app_internal.m08_lock_pair(job.space_id)
                AND EXISTS (
                SELECT 1 FROM account_platform.resource_grants g
                JOIN account_platform.resources r ON r.id = g.resource_id
                AND r.deleted_at IS NULL
                WHERE g.resource_id = job.source_id AND g.grantee_id = job.recipient_id
                AND g.space_id = job.space_id AND g.revoked_at IS NULL
                FOR SHARE OF g, r
            ) THEN
                SELECT COALESCE(p.enabled, TRUE),
                    p.type_preferences->'m08_surprise_revealed' IS DISTINCT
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
                        job.recipient_id, job.space_id, 'm08_surprise_revealed', 'M08', job.source_id,
                        'Một bất ngờ đã sẵn sàng',
                        CASE WHEN v_quiet THEN 'quiet.recorded' END,
                        '/special-moments/surprises/' || job.source_id,
                        CASE WHEN v_quiet THEN 'low' ELSE 'normal' END,
                        FALSE,
                        'm08:surprise:' || job.source_id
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
                UPDATE app_internal.outbox SET attempts = attempts + 1, available_at = app_internal.m08_now
                    () + INTERVAL '1 minute'
                WHERE event_id = job.event_id;
            END;
        END LOOP;
        RETURN sent;
    END
$$;

CREATE FUNCTION app_internal.m08_surprise_page(h TEXT, p_id UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    shown record;
BEGIN
    SELECT * INTO shown FROM app_internal.read_secret_surprise(h, p_id);
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF app_internal.m08_standard_resource_owner(h, p_id) THEN
        RETURN to_jsonb(shown) || jsonb_build_object('owner', TRUE);
    END IF;
    IF shown.state = 'scheduled' THEN
        RETURN jsonb_build_object('id', p_id, 'state', 'scheduled', 'reveal_mode', 'teaser',
            'teaser_text', shown.teaser_text);
    END IF;
    RETURN to_jsonb(shown);
END
$$;

CREATE FUNCTION app_internal.read_secret_surprise(p_session_hash TEXT, p_id UUID)
RETURNS TABLE(
    id UUID,
    title TEXT,
    content TEXT,
    state TEXT,
    reveal_mode TEXT,
    teaser_text TEXT,
    revealed_at TIMESTAMP WITH TIME ZONE,
    opened BOOLEAN,
    anniversary_date DATE
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    item special_moments.secret_surprises;
BEGIN
    IF actor IS NULL OR p_id IS NULL THEN
        RETURN;
    END IF;
    SELECT s.* INTO item FROM special_moments.secret_surprises s
    JOIN account_platform.resources r ON r.id = s.id AND r.deleted_at IS NULL
    WHERE s.id = p_id AND (s.owner_id = actor OR s.recipient_id = actor) FOR UPDATE OF s;
    IF NOT FOUND THEN
        RETURN;
    END IF;
    IF item.state = 'scheduled' AND item.reveal_at <= app_internal.m08_now()
        AND
    app_internal.m08_reveal_due(p_id, item.version) THEN
        SELECT s.* INTO item FROM special_moments.secret_surprises s
            WHERE s.id = p_id;
    END IF;
    IF actor <> item.owner_id THEN
        IF item.state NOT IN ('scheduled', 'revealed') OR NOT app_internal.m08_lock_pair(item.space_id)
            OR app_internal.m08_member_space(item.owner_id, actor) IS DISTINCT
            FROM item.space_id THEN
            RETURN;
        END IF;
        IF item.state = 'scheduled' THEN
            IF item.reveal_mode = 'teaser' THEN
                RETURN QUERY SELECT item.id, NULL::TEXT, NULL::TEXT, item.state, item.reveal_mode,
                    item.teaser_text,
                    NULL::TIMESTAMPTZ, FALSE, NULL::DATE;
            END IF;
            RETURN;
        END IF;
        PERFORM FROM account_platform.resource_grants g WHERE g.resource_id = p_id
            AND g.grantee_id = actor AND g.space_id = item.space_id
            AND g.revoked_at IS NULL FOR SHARE;
        IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash, p_id) THEN
            RETURN;
        END IF;
    END IF;
    RETURN QUERY SELECT item.id, item.title, item.content, item.state, item.reveal_mode, item.teaser_text,
        item.revealed_at, actor = item.recipient_id AND item.opened_at IS NOT NULL,
        (SELECT a.original_date FROM couple_calendar.anniversaries a
        WHERE a.id = item.anniversary_id AND app_internal.can_read_resource(p_session_hash, a.id));
END
$$;

CREATE FUNCTION app_internal.register_secret_surprise(
    p_session_hash TEXT,
    p_command UUID,
    p_id UUID,
    p_recipient UUID,
    p_anniversary UUID,
    p_title TEXT,
    p_content TEXT,
    p_reveal_at TIMESTAMP WITH TIME ZONE,
    p_timezone TEXT,
    p_mode TEXT,
    p_teaser TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    target_space UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_recipient IS NULL
        OR p_title IS NULL OR p_content IS NULL
        OR p_reveal_at IS NULL OR p_timezone IS NULL OR p_mode NOT IN ('secret', 'teaser')
        OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR length(p_content) > 12000
        OR (p_mode = 'secret' AND p_teaser IS NOT NULL)
        OR (p_mode = 'teaser' AND (p_teaser IS NULL OR length(p_teaser) > 240))
        OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_timezone)
        OR (p_anniversary IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM couple_calendar.anniversaries a
        JOIN account_platform.resources r ON r.id = a.id
        WHERE a.id = p_anniversary AND r.module = 'M05' AND r.kind = 'anniversary'
        AND r.deleted_at IS NULL AND app_internal.can_read_resource(p_session_hash, a.id)
    )) THEN
        RAISE EXCEPTION 'invalid surprise' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_id, p_recipient, p_anniversary, btrim(p_title), p_content, p_reveal_at, p_timezone, p_mode,
        p_teaser
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'surprise.schedule'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'surprise command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT m.space_id INTO target_space
    FROM account_platform.couple_memberships m
    JOIN account_platform.couple_spaces s ON s.id = m.space_id AND s.state = 'active'
    JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
    WHERE m.account_id = actor AND EXISTS (
        SELECT 1 FROM account_platform.couple_memberships other
        JOIN account_platform.accounts oa ON oa.id = other.account_id
        AND oa.state = 'active'
        WHERE other.space_id = m.space_id AND other.account_id = p_recipient
        AND other.account_id <> actor
    ) LIMIT 1;
    IF target_space IS NULL OR app_internal.lock_active_space_write(p_session_hash, target_space) IS
        DISTINCT FROM actor
        OR app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor
        OR (p_anniversary IS NOT NULL AND NOT app_internal.can_read_resource(p_session_hash,
        p_anniversary))
    THEN
        RAISE EXCEPTION 'surprise recipient denied' USING ERRCODE = '42501';
    END IF;
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (p_id, 'M08', 'surprise', actor, 'standard');
    INSERT INTO special_moments.secret_surprises(
        id, owner_id, recipient_id, space_id, anniversary_id, title, content, reveal_at,
        reveal_timezone, reveal_mode, teaser_text
    ) VALUES (
        p_id, actor, p_recipient, target_space, p_anniversary, btrim(p_title), p_content,
        p_reveal_at, p_timezone, p_mode, p_teaser
    );
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'surprise.schedule', fingerprint, p_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M08', 'surprise.schedule', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.list_secret_surprises(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    title TEXT,
    state TEXT,
    reveal_mode TEXT,
    reveal_at TIMESTAMP WITH TIME ZONE,
    revealed_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.id, s.title, s.state, s.reveal_mode, s.reveal_at, s.revealed_at
        FROM (
        SELECT (j->>'id')::UUID id, j->>'title' title, j->>'state' state,
        j->>'mode' reveal_mode, (j->>'reveal_at')::TIMESTAMPTZ reveal_at, (j->>'revealed_at')::TIMESTAMPTZ
        revealed_at
        FROM app_internal.m08_surprise_inbox(p_session_hash) j
    ) s ORDER BY s.reveal_at, s.id
$$;
