-- Account Platform / Notifications

CREATE FUNCTION app_internal.enqueue_platform_notification(
    p_recipient_id UUID,
    p_space_id UUID,
    p_notification_type TEXT,
    p_source_module TEXT,
    p_source_id UUID,
    p_title_key TEXT,
    p_body_key TEXT,
    p_link_href TEXT,
    p_dedup_key TEXT,
    p_is_essential BOOLEAN DEFAULT FALSE,
    p_event_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp()
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_enabled BOOLEAN := TRUE;
    v_type_enabled BOOLEAN := TRUE;
    v_quiet BOOLEAN := FALSE;
    v_priority TEXT := 'normal';
    v_body TEXT := p_body_key;
    v_inserted INTEGER := 0;
BEGIN
    IF p_recipient_id IS NULL OR p_notification_type IS NULL OR p_dedup_key IS NULL THEN
        RETURN FALSE;
    END IF;
    IF p_link_href IS NOT NULL AND p_link_href !~ '^/(?!/)([a-zA-Z0-9/_-]+)$' THEN
        RETURN FALSE;
    END IF;

    IF p_is_essential THEN
        v_priority := 'high';
    ELSE
        SELECT COALESCE(p.enabled, TRUE),
            p.type_preferences->p_notification_type IS DISTINCT FROM 'false'::JSONB
        INTO v_enabled, v_type_enabled
        FROM (SELECT 1) one
        LEFT JOIN account_platform.notification_preferences p ON p.account_id = p_recipient_id;
        IF NOT COALESCE(v_enabled, TRUE) OR NOT COALESCE(v_type_enabled, TRUE) THEN
            RETURN FALSE;
        END IF;
        v_quiet := app_internal.m09_is_quiet_hours(p_recipient_id, COALESCE(p_event_at,
            clock_timestamp()));
        IF v_quiet THEN
            v_priority := 'low';
            v_body := 'quiet.recorded';
        END IF;
    END IF;

    INSERT INTO account_platform.notifications(
        recipient_id, space_id, notification_type, source_module, source_id,
        title_key, body_key, link_href, priority, is_essential, created_at, dedup_key
    )
    VALUES (
        p_recipient_id, p_space_id, p_notification_type, p_source_module, p_source_id,
        p_title_key, v_body, p_link_href, v_priority, COALESCE(p_is_essential, FALSE),
        COALESCE(p_event_at, clock_timestamp()), p_dedup_key
    )
    ON CONFLICT (recipient_id, dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;
    GET DIAGNOSTICS v_inserted = ROW_COUNT;
    RETURN v_inserted > 0;
EXCEPTION
    WHEN OTHERS THEN
        -- DEC-07 / D29: notification failures must never roll back saved domain writes.
        RETURN FALSE;
    END;
$_$;

CREATE FUNCTION app_internal.hide_notification(p_session_hash TEXT, p_notification UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_row account_platform.notifications%ROWTYPE;
BEGIN
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL OR p_notification IS NULL THEN
        RETURN FALSE;
    END IF;
    SELECT * INTO v_row
    FROM account_platform.notifications
    WHERE id = p_notification
        AND recipient_id = v_actor
    FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.notification_row_visible(p_session_hash, v_row) THEN
        RETURN FALSE;
    END IF;
    UPDATE account_platform.notifications
    SET hidden_at = COALESCE(hidden_at, now())
    WHERE id = p_notification
        AND recipient_id = v_actor;
    INSERT INTO account_platform.notification_audit(actor_id, notification_id, action, space_id)
    VALUES (v_actor, p_notification, 'hide', v_row.space_id);
    RETURN TRUE;
END;
$$;

CREATE FUNCTION app_internal.mark_all_notifications_read(p_session_hash TEXT)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_updated BIGINT := 0;
BEGIN
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RETURN 0;
    END IF;
    WITH target AS (
        SELECT n.id
        FROM account_platform.notifications n
        WHERE n.recipient_id = v_actor
        AND n.read_at IS NULL
        AND app_internal.notification_row_visible(p_session_hash, n)
        ORDER BY n.id
        FOR UPDATE
    ),
        up AS (
        UPDATE account_platform.notifications n
        SET read_at = now()
        FROM target t
        WHERE n.id = t.id
        RETURNING n.id
    )
    SELECT count(*) INTO v_updated FROM up;
    IF v_updated > 0 THEN
        INSERT INTO account_platform.notification_audit(actor_id, action)
        VALUES (v_actor, 'read_all');
    END IF;
    RETURN v_updated;
END;
$$;

CREATE FUNCTION app_internal.mark_notification_read(p_session_hash TEXT, p_notification UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_row account_platform.notifications%ROWTYPE;
BEGIN
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL OR p_notification IS NULL THEN
        RETURN FALSE;
    END IF;
    SELECT * INTO v_row
    FROM account_platform.notifications
    WHERE id = p_notification
        AND recipient_id = v_actor
    FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.notification_row_visible(p_session_hash, v_row) THEN
        RETURN FALSE;
    END IF;
    UPDATE account_platform.notifications
    SET read_at = COALESCE(read_at, now())
    WHERE id = p_notification
        AND recipient_id = v_actor;
    INSERT INTO account_platform.notification_audit(actor_id, notification_id, action, space_id)
    VALUES (v_actor, p_notification, 'read', v_row.space_id);
    RETURN TRUE;
END;
$$;

CREATE FUNCTION app_internal.notification_row_visible(
    p_session_hash TEXT,
    p_notif account_platform.notifications
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
BEGIN
    IF v_actor IS NULL OR p_notif.id IS NULL THEN
        RETURN FALSE;
    END IF;
    IF p_notif.recipient_id <> v_actor
        OR p_notif.hidden_at IS NOT NULL
        OR (p_notif.expires_at IS NOT NULL AND p_notif.expires_at <= now()) THEN
        RETURN FALSE;
    END IF;

    IF p_notif.source_module IS NULL AND p_notif.source_id IS NULL THEN
        RETURN TRUE;
    END IF;

    IF p_notif.source_module = 'M10' THEN
        IF p_notif.source_id IS NOT NULL THEN
            RETURN FALSE;
        END IF;
        IF p_notif.space_id IS NULL THEN
            RETURN TRUE;
        END IF;
        RETURN EXISTS (
            SELECT 1
            FROM account_platform.couple_memberships m
            WHERE m.space_id = p_notif.space_id
            AND m.account_id = v_actor
        );
    END IF;

    IF p_notif.source_module = 'M08' AND p_notif.notification_type = 'm08_capsule_ready' THEN
        RETURN p_notif.source_id IS NOT NULL
            AND p_notif.space_id = app_internal.m08_capsule_space(p_notif.source_id)
            AND p_notif.dedup_key = 'm08:capsule:' || p_notif.source_id
            AND p_notif.link_href = '/special-moments/capsules/' || p_notif.source_id
            AND EXISTS (
            SELECT 1 FROM app_internal.available_time_capsules(p_session_hash, p_notif.source_id)
        );
    END IF;

    IF p_notif.source_module = 'M08' AND p_notif.notification_type = 'm08_letter_delivered' THEN
        RETURN p_notif.source_id IS NOT NULL
            AND p_notif.dedup_key = 'm08:letter:' || p_notif.source_id
            AND p_notif.link_href = '/special-moments/letters/' || p_notif.source_id
            AND EXISTS (
            SELECT 1
            FROM special_moments.love_letters l
            JOIN account_platform.resources r ON r.id = l.id AND r.deleted_at IS NULL
            JOIN account_platform.couple_spaces s ON s.id = l.space_id
            AND s.state = 'active'
            WHERE l.id = p_notif.source_id
            AND l.space_id = p_notif.space_id
            AND l.recipient_id = v_actor
            AND l.state = 'delivered'
        )
            AND app_internal.m08_reveal_policy(p_notif.space_id) = 'Allowed'
            AND app_internal.can_read_resource(p_session_hash, p_notif.source_id);
    END IF;

    IF p_notif.source_module = 'M08' AND p_notif.notification_type = 'm08_surprise_revealed' THEN
        RETURN p_notif.source_id IS NOT NULL
            AND p_notif.dedup_key = 'm08:surprise:' || p_notif.source_id
            AND p_notif.link_href = '/special-moments/surprises/' || p_notif.source_id
            AND EXISTS (
            SELECT 1
            FROM special_moments.secret_surprises s
            JOIN account_platform.resources r ON r.id = s.id AND r.deleted_at IS NULL
            JOIN account_platform.couple_spaces cs ON cs.id = s.space_id
            AND cs.state = 'active'
            WHERE s.id = p_notif.source_id
            AND s.space_id = p_notif.space_id
            AND s.recipient_id = v_actor
            AND s.state = 'revealed'
        )
            AND app_internal.m08_reveal_policy(p_notif.space_id) = 'Allowed'
            AND app_internal.can_read_resource(p_session_hash, p_notif.source_id);
    END IF;

    IF p_notif.source_module = 'M09' THEN
        RETURN app_internal.m09_notification_visible(p_session_hash, p_notif.id);
    END IF;

    RETURN p_notif.source_id IS NOT NULL
        AND EXISTS (
        SELECT 1
        FROM account_platform.resources r
        WHERE r.id = p_notif.source_id
        AND r.module = p_notif.source_module
        AND r.deleted_at IS NULL
    )
        AND app_internal.can_read_resource(p_session_hash, p_notif.source_id);
END;
$$;

CREATE FUNCTION app_internal.notify_essential_security_event()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NEW.event_type IN ('password_changed', 'mfa_enabled', 'mfa_removed', 'login_rate_limited')
        THEN
        PERFORM app_internal.enqueue_platform_notification(
            NEW.account_id,
            NULL,
            'security',
            'M10',
            NULL,
            'security.' || NEW.event_type,
            NULL,
            '/account/security-activity',
            'm10:security:' || NEW.id::TEXT,
            TRUE,
            NEW.created_at
        );
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.notify_space_frozen()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF OLD.state IS DISTINCT FROM 'frozen' AND NEW.state = 'frozen' THEN
        PERFORM app_internal.enqueue_platform_notification(
            m.account_id,
            NEW.id,
            'space',
            'M10',
            NULL,
            'space.frozen',
            NULL,
            '/account/spaces',
            'm10:space:frozen:' || NEW.id::TEXT || ':' || NEW.version::TEXT,
            TRUE,
            clock_timestamp()
        )
        FROM account_platform.couple_memberships m
        WHERE m.space_id = NEW.id;
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.open_notification_target(
    p_session_hash TEXT,
    p_notification_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_row account_platform.notifications%ROWTYPE;
    v_href TEXT;
BEGIN
    IF v_actor IS NULL OR p_notification_id IS NULL THEN
        RETURN jsonb_build_object('available', FALSE);
    END IF;
    SELECT * INTO v_row
    FROM account_platform.notifications
    WHERE id = p_notification_id
        AND recipient_id = v_actor;
    IF NOT FOUND OR NOT app_internal.notification_row_visible(p_session_hash, v_row) THEN
        RETURN jsonb_build_object('available', FALSE);
    END IF;
    IF v_row.source_module = 'M09' THEN
        RETURN app_internal.m09_resolve_notification_link(p_session_hash, v_row.id);
    END IF;
    v_href := v_row.link_href;
    IF v_href IS NULL OR v_href !~ '^/(?!/)([a-zA-Z0-9/_-]+)$' THEN
        RETURN jsonb_build_object('available', FALSE);
    END IF;
    RETURN jsonb_build_object(
        'available', TRUE,
        'href', v_href,
        'sourceModule', v_row.source_module,
        'notificationType', v_row.notification_type
    );
END;
$_$;

CREATE FUNCTION app_internal.read_notification_preferences(p_session_hash TEXT)
RETURNS TABLE(
    version BIGINT,
    enabled BOOLEAN,
    quiet_hours_enabled BOOLEAN,
    quiet_start_minutes INTEGER,
    quiet_end_minutes INTEGER,
    type_preferences JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT p.version, p.enabled, p.quiet_hours_enabled, p.quiet_start_minutes, p.quiet_end_minutes,
        p.type_preferences
    FROM account_platform.notification_preferences p
    WHERE p.account_id = app_internal.session_actor(p_session_hash)
    UNION ALL
    SELECT 0::BIGINT, TRUE, FALSE, 1320, 360, '{}'::JSONB
    WHERE NOT EXISTS (SELECT 1 FROM account_platform.notification_preferences
        WHERE account_id = app_internal.session_actor(p_session_hash))
    LIMIT 1;
$$;

CREATE FUNCTION app_internal.update_notification_preferences(
    p_session_hash TEXT,
    p_command UUID,
    p_version BIGINT,
    p_enabled BOOLEAN,
    p_quiet_enabled BOOLEAN,
    p_quiet_start INTEGER,
    p_quiet_end INTEGER,
    p_type_preferences JSONB
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    cur_version BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    res UUID;
    kv record;
    key_count INTEGER := 0;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL
        OR p_version IS NULL
        OR p_version < 0
        OR p_enabled IS NULL
        OR p_quiet_enabled IS NULL
        OR p_quiet_start IS NULL OR p_quiet_start < 0 OR p_quiet_start > 1439
        OR p_quiet_end IS NULL OR p_quiet_end < 0 OR p_quiet_end > 1439
        OR p_type_preferences IS NULL
        OR jsonb_typeof(p_type_preferences) <> 'object' THEN
        RAISE EXCEPTION 'invalid preferences' USING ERRCODE = '22023';
    END IF;

    FOR kv IN SELECT KEY, value FROM jsonb_each(p_type_preferences) LOOP
        key_count := key_count + 1;
        IF key_count > 32
            OR kv.key !~ '^[a-z][a-z0-9_]{0,63}$'
            OR jsonb_typeof(kv.value) <> 'boolean' THEN
            RAISE EXCEPTION 'invalid preferences' USING ERRCODE = '22023';
        END IF;
        -- BR-M10-62: essential security notifications cannot be disabled.
        IF kv.key = 'security' AND kv.value = 'false'::JSONB THEN
            RAISE EXCEPTION 'invalid preferences' USING ERRCODE = '22023';
        END IF;
    END LOOP;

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
        sha256(
        convert_to(
        jsonb_build_array(
        p_version, p_enabled, p_quiet_enabled, p_quiet_start, p_quiet_end, p_type_preferences
    )::TEXT,
        'UTF8'
    )
    ),
        'hex'
    );
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10'
            OR prior.action <> 'notifications.preferences.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    SELECT version INTO cur_version
    FROM account_platform.notification_preferences
    WHERE account_id = actor
    FOR UPDATE;
    IF COALESCE(cur_version, 0) <> p_version THEN
        RAISE EXCEPTION 'preferences conflict' USING ERRCODE = '23505';
    END IF;

    IF cur_version IS NULL THEN
        INSERT INTO account_platform.notification_preferences(
            account_id, version, enabled, quiet_hours_enabled,
            quiet_start_minutes, quiet_end_minutes, type_preferences, updated_at
        )
        VALUES (
            actor, 1, p_enabled, p_quiet_enabled,
            p_quiet_start, p_quiet_end, p_type_preferences, now()
        )
        RETURNING account_id INTO res;
    ELSE
        UPDATE account_platform.notification_preferences
        SET version = cur_version + 1,
            enabled = p_enabled,
            quiet_hours_enabled = p_quiet_enabled,
            quiet_start_minutes = p_quiet_start,
            quiet_end_minutes = p_quiet_end,
            type_preferences = p_type_preferences,
            updated_at = now()
        WHERE account_id = actor
        RETURNING account_id INTO res;
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'notifications.preferences.update', fingerprint, res);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'notifications.preferences.update', res);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (
        gen_random_uuid(), actor, p_command, 'M10', res,
        (SELECT version FROM account_platform.notification_preferences
        WHERE account_id = actor),
        'notifications.preferences.updated'
    );
    RETURN res;
END;
$_$;

CREATE FUNCTION app_internal.read_notifications(
    p_session_hash TEXT,
    p_limit INTEGER DEFAULT 50,
    p_include_read BOOLEAN DEFAULT TRUE
)
RETURNS TABLE(
    id UUID,
    notification_type TEXT,
    space_id UUID,
    source_module TEXT,
    source_id UUID,
    title_key TEXT,
    body_key TEXT,
    link_href TEXT,
    priority TEXT,
    is_essential BOOLEAN,
    read_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT
    n.id, n.notification_type, n.space_id, n.source_module, n.source_id,
        n.title_key, n.body_key, n.link_href, n.priority, n.is_essential,
        n.read_at, n.created_at
    FROM account_platform.notifications n
    WHERE n.recipient_id = app_internal.session_actor(p_session_hash)
        AND (p_include_read OR n.read_at IS NULL)
        AND app_internal.notification_row_visible(p_session_hash, n)
    ORDER BY n.created_at DESC, n.id DESC
    LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 50), 100));
$$;

CREATE FUNCTION app_internal.unread_notification_count(p_session_hash TEXT)
RETURNS BIGINT
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT count(*)
    FROM account_platform.notifications n
    WHERE n.recipient_id = app_internal.session_actor(p_session_hash)
        AND n.read_at IS NULL
        AND app_internal.notification_row_visible(p_session_hash, n);
$$;
