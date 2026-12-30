-- Couple Interaction / Notifications

CREATE FUNCTION app_internal.m09_activity_feed(
    p_session_hash TEXT,
    p_cursor_occurred_at TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_cursor_id UUID DEFAULT NULL::UUID,
    p_limit INTEGER DEFAULT 20,
    p_source_module TEXT DEFAULT NULL::TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_lim INTEGER := GREATEST(1, LEAST(COALESCE(p_limit, 20), 50));
    v_row couple_interaction.activity_events%ROWTYPE;
    v_res record;
    v_comment couple_interaction.comments
    %ROWTYPE;
    v_items JSONB := '[]'::JSONB;
    v_count INTEGER := 0;
    v_last_at TIMESTAMPTZ := NULL;
    v_last_id UUID := NULL;
    v_has_more BOOLEAN := FALSE;
    v_snippet TEXT;
BEGIN
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_source_module IS NOT NULL AND p_source_module !~ '^M0[1-8]$' THEN
        RAISE EXCEPTION 'invalid module filter' USING ERRCODE = '22023';
    END IF;

    FOR v_row IN
    SELECT ae.* FROM couple_interaction.activity_events ae
    WHERE (p_source_module IS NULL OR ae.source_module = p_source_module)
        AND (
        p_cursor_occurred_at IS NULL
        OR (ae.occurred_at, ae.id) < (p_cursor_occurred_at, p_cursor_id)
    )
    ORDER BY ae.occurred_at DESC, ae.id DESC
    LOOP
        SELECT * INTO v_res
        FROM app_internal.m09_resolve_target(p_session_hash, v_row.source_module, v_row.target_type,
            v_row.target_id);
        IF NOT v_res.allowed_view THEN
            CONTINUE;
        END IF;

        v_snippet := NULL;
        IF v_row.comment_id IS NOT NULL THEN
            SELECT * INTO v_comment FROM couple_interaction.comments
            WHERE id = v_row.comment_id;
            IF NOT FOUND OR v_comment.state <> 'active' THEN
                IF v_row.event_type IN ('comment.created', 'reply.created', 'comment.edited') THEN
                    CONTINUE;
                END IF;
            ELSE
                v_snippet := LEFT(v_comment.body, 140);
            END IF;
        END IF;

        IF v_count >= v_lim THEN
            v_has_more := TRUE;
            EXIT;
        END IF;

        v_items := v_items || jsonb_build_array(jsonb_build_object(
            'id', v_row.id,
            'sourceModule', v_row.source_module,
            'targetType', v_row.target_type,
            'targetId', v_row.target_id,
            'safeLabel', v_res.safe_label,
            'linkHref', v_res.link_href,
            'actorId', v_row.actor_id,
            'actorLabel', app_internal.m09_display_name(v_actor, v_row.actor_id),
            'isSelf', v_row.actor_id = v_actor,
            'eventType', v_row.event_type,
            'commentId', v_row.comment_id,
            'reactionType', v_row.reaction_type,
            'snippet', v_snippet,
            'occurredAt', v_row.occurred_at
        ));
        v_count := v_count + 1;
        v_last_at := v_row.occurred_at;
        v_last_id := v_row.id;
    END LOOP;

    RETURN jsonb_build_object(
        'items', v_items,
        'nextCursor', CASE WHEN v_has_more THEN jsonb_build_object('occurredAt', v_last_at, 'id',
        v_last_id) ELSE NULL END
    );
END;
$_$;

CREATE FUNCTION app_internal.m09_dispatch_notifications(p_limit INTEGER DEFAULT 100)
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_lim INTEGER := GREATEST(1, LEAST(COALESCE(p_limit, 100), 200));
    v_ev app_internal.outbox%ROWTYPE;
    v_now TIMESTAMPTZ := app_internal.m09_now();
    v_processed INTEGER := 0;
    v_ae couple_interaction.activity_events%ROWTYPE;
    v_comment couple_interaction.comments
    %ROWTYPE;
    v_parent couple_interaction.comments
    %ROWTYPE;
    v_src_mod TEXT;
    v_tgt_type TEXT;
    v_tgt_id UUID;
    v_comment_id UUID;
    v_reaction_type TEXT;
    v_category TEXT;
    v_title_key TEXT;
    v_body_key TEXT;
    v_priority TEXT;
    v_actor_res record;
    v_rec_res record;
    v_recipient UUID;
    v_enabled BOOLEAN;
    v_type_enabled BOOLEAN;
    v_quiet BOOLEAN;
    v_existing_notif UUID;
    v_notif_id UUID;
    v_space UUID;
    v_dedup TEXT;
BEGIN
    FOR v_ev IN
    SELECT * FROM app_internal.outbox
    WHERE source_module = 'M09'
        AND completed_at IS NULL
        AND available_at <= v_now
    ORDER BY created_at ASC, event_id ASC
    LIMIT v_lim
    FOR UPDATE SKIP LOCKED
    LOOP
        v_src_mod := NULL;
        v_tgt_type := NULL;
        v_tgt_id := NULL;
        v_comment_id := NULL;
        v_reaction_type := NULL;
        v_recipient := NULL;
        v_category := NULL;

        IF v_ev.event_type IN ('m09.reaction.set', 'm09.reaction.removed') THEN
            SELECT * INTO v_ae FROM couple_interaction.activity_events
                WHERE id = v_ev.source_id;
            IF FOUND THEN
                v_src_mod := v_ae.source_module;
                v_tgt_type := v_ae.target_type;
                v_tgt_id := v_ae.target_id;
                v_reaction_type := v_ae.reaction_type;
                v_category := 'm09_reaction';
                v_title_key := 'm09.reaction.new';
                SELECT * INTO v_actor_res FROM app_internal.m09_resolve_target_for_account(v_ev.actor_id,
                    NULL, v_src_mod, v_tgt_type, v_tgt_id);
                IF v_actor_res.owner_id IS NOT NULL AND v_actor_res.owner_id <> v_ev.actor_id THEN
                    v_recipient := v_actor_res.owner_id;
                ELSE
                    v_recipient := app_internal.m09_active_partner(v_ev.actor_id);
                END IF;
            END IF;
        ELSIF v_ev.event_type IN ('m09.comment.created', 'm09.reply.created', 'm09.mention.created')
            THEN
            SELECT * INTO v_comment FROM couple_interaction.comments
            WHERE id = v_ev.source_id;
            IF FOUND AND v_comment.state = 'active' THEN
                v_src_mod := v_comment.source_module;
                v_tgt_type := v_comment.target_type;
                v_tgt_id := v_comment.target_id;
                v_comment_id := v_comment.id;
                IF v_ev.event_type = 'm09.mention.created' THEN
                    v_category := 'm09_mention';
                    v_title_key := 'm09.mention.new';
                    SELECT m.mentioned_account_id INTO v_recipient
                    FROM couple_interaction.comment_mentions m
                    WHERE m.comment_id = v_comment.id
                        AND m.comment_version = v_ev.source_revision
                        AND m.notified_at IS NULL
                    LIMIT 1;
                ELSIF v_ev.event_type = 'm09.reply.created' THEN
                    v_category := 'm09_reply';
                    v_title_key := 'm09.reply.new';
                    SELECT * INTO v_parent FROM couple_interaction.comments
                    WHERE id = v_comment.reply_to_comment_id;
                    IF FOUND AND v_parent.author_id <> v_ev.actor_id THEN
                        v_recipient := v_parent.author_id;
                    ELSE
                        v_recipient := app_internal.m09_active_partner(v_ev.actor_id);
                    END IF;
                ELSE
                    v_category := 'm09_comment';
                    v_title_key := 'm09.comment.new';
                    SELECT * INTO v_actor_res FROM app_internal.m09_resolve_target_for_account(v_ev.actor_id,
                        NULL, v_src_mod, v_tgt_type, v_tgt_id);
                    IF v_actor_res.owner_id IS NOT NULL AND v_actor_res.owner_id <> v_ev.actor_id
                        THEN
                        v_recipient := v_actor_res.owner_id;
                    ELSE
                        v_recipient := app_internal.m09_active_partner(v_ev.actor_id);
                    END IF;
                END IF;
            END IF;
        END IF;

        -- Deliver only if target resolved, recipient is not self, and recipient currently passes live ACL + preferences.
        IF v_src_mod IS NOT NULL AND v_recipient IS NOT NULL AND v_recipient <> v_ev.actor_id THEN
            SELECT * INTO v_rec_res
            FROM app_internal.m09_resolve_target_for_account(v_recipient, NULL, v_src_mod,
                v_tgt_type, v_tgt_id);

            IF v_rec_res.allowed_view AND app_internal.m09_target_extra_acl(v_recipient, v_src_mod,
                v_tgt_type, v_tgt_id) THEN
                IF v_ev.event_type = 'm09.reaction.removed' THEN
                    -- If reaction was removed before the alert was read, hide the unread alert.
                    UPDATE account_platform.notifications n
                    SET hidden_at = v_now
                    FROM couple_interaction.notification_refs nr
                    WHERE nr.notification_id = n.id
                        AND nr.recipient_id = v_recipient
                        AND nr.source_module = v_src_mod
                        AND nr.target_type = v_tgt_type
                        AND nr.target_id = v_tgt_id
                        AND nr.actor_id = v_ev.actor_id
                        AND nr.category = 'm09_reaction'
                        AND n.read_at IS NULL
                        AND n.hidden_at IS NULL;
                ELSE
                    SELECT COALESCE(p.enabled, TRUE),
                        COALESCE((p.type_preferences ->> v_category)::BOOLEAN, TRUE)
                    INTO v_enabled, v_type_enabled
                    FROM (SELECT 1) one
                    LEFT JOIN account_platform.notification_preferences p ON p.account_id =
                        v_recipient;

                    IF COALESCE(v_enabled, TRUE) AND COALESCE(v_type_enabled, TRUE) THEN
                        v_quiet := app_internal.m09_is_quiet_hours(v_recipient, v_now);
                        v_priority := CASE WHEN v_quiet OR v_category = 'm09_reaction' THEN 'low'
                            ELSE 'normal' END;
                        v_body_key := CASE WHEN v_quiet THEN 'm09.quiet'
                            ELSE 'm09.safe' END;

                        SELECT m.space_id INTO v_space
                        FROM account_platform.couple_memberships m
                        JOIN account_platform.couple_spaces s ON s.id = m.space_id
                            AND s.state = 'active'
                        WHERE m.account_id = v_recipient
                        LIMIT 1;

                        IF v_category = 'm09_reaction' THEN
                            -- Coalesce rapid reaction changes into one unread notification (QA-11, DEC-07.A3).
                            SELECT nr.notification_id INTO v_existing_notif
                            FROM couple_interaction.notification_refs nr
                            JOIN account_platform.notifications n ON n.id = nr.notification_id
                            WHERE nr.recipient_id = v_recipient
                                AND nr.source_module = v_src_mod
                                AND nr.target_type = v_tgt_type
                                AND nr.target_id = v_tgt_id
                                AND nr.actor_id = v_ev.actor_id
                                AND nr.category = 'm09_reaction'
                                AND n.read_at IS NULL
                                AND n.hidden_at IS NULL
                            ORDER BY n.created_at DESC
                            LIMIT 1;

                            IF v_existing_notif IS NOT NULL THEN
                                UPDATE account_platform.notifications
                                SET created_at = v_now, priority = v_priority, body_key = v_body_key
                                WHERE id = v_existing_notif;
                                UPDATE couple_interaction.notification_refs
                                SET reaction_type = v_reaction_type, event_id = v_ev.event_id
                                WHERE notification_id = v_existing_notif;
                            ELSE
                                v_notif_id := gen_random_uuid();
                                v_dedup := 'm09:reaction:' || v_ev.event_id::TEXT;
                                INSERT INTO account_platform.notifications(
                                    id, recipient_id, space_id, notification_type, source_module,
                                    source_id,
                                    title_key, body_key, link_href, priority, is_essential,
                                    created_at, dedup_key
                                ) VALUES (
                                    v_notif_id, v_recipient, v_space, v_category, 'M09', v_tgt_id,
                                    v_title_key, v_body_key, '/interactions/open/' || v_notif_id::TEXT,
                                    v_priority, FALSE, v_now, v_dedup
                                ) ON CONFLICT (recipient_id, dedup_key)
                                    WHERE dedup_key IS NOT NULL DO NOTHING;

                                IF FOUND THEN
                                    INSERT INTO couple_interaction.notification_refs(
                                        event_id, notification_id, recipient_id, source_module,
                                        target_type, target_id,
                                        comment_id, actor_id, reaction_type, category, created_at
                                    ) VALUES (
                                        v_ev.event_id, v_notif_id, v_recipient, v_src_mod,
                                        v_tgt_type, v_tgt_id,
                                        NULL, v_ev.actor_id, v_reaction_type, v_category, v_now
                                    );
                                END IF;
                            END IF;
                        ELSE
                            -- Comment / Reply / Mention: strict event-identity dedup.
                            v_dedup := 'm09:' || v_category || ':' || v_ev.event_id::TEXT;
                            v_notif_id := gen_random_uuid();
                            INSERT INTO account_platform.notifications(
                                id, recipient_id, space_id, notification_type, source_module,
                                source_id,
                                title_key, body_key, link_href, priority, is_essential, created_at,
                                dedup_key
                            ) VALUES (
                                v_notif_id, v_recipient, v_space, v_category, 'M09', v_tgt_id,
                                v_title_key, v_body_key, '/interactions/open/' || v_notif_id::TEXT,
                                v_priority, FALSE, v_now, v_dedup
                            ) ON CONFLICT (recipient_id, dedup_key)
                                WHERE dedup_key IS NOT NULL DO NOTHING;

                            IF FOUND THEN
                                INSERT INTO couple_interaction.notification_refs(
                                    event_id, notification_id, recipient_id, source_module,
                                    target_type, target_id,
                                    comment_id, actor_id, reaction_type, category, created_at
                                ) VALUES (
                                    v_ev.event_id, v_notif_id, v_recipient, v_src_mod, v_tgt_type,
                                    v_tgt_id,
                                    v_comment_id, v_ev.actor_id, NULL, v_category, v_now
                                );
                            END IF;
                            IF v_ev.event_type = 'm09.mention.created' THEN
                                UPDATE couple_interaction.comment_mentions
                                SET notified_at = v_now
                                WHERE comment_id = v_comment_id AND mentioned_account_id =
                                    v_recipient AND notified_at IS NULL;
                            END IF;
                        END IF;
                    END IF;
                END IF;
            END IF;
        END IF;

        UPDATE app_internal.outbox
        SET completed_at = v_now, attempts = attempts + 1
        WHERE event_id = v_ev.event_id;
        v_processed := v_processed + 1;
    END LOOP;

    RETURN v_processed;
END;
$$;

CREATE FUNCTION app_internal.m09_is_quiet_hours(
    p_account_id UUID,
    p_at TIMESTAMP WITH TIME ZONE
)
RETURNS BOOLEAN
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_prefs account_platform.notification_preferences%ROWTYPE;
    v_tz TEXT;
    v_local TIME;
    v_mins INTEGER;
BEGIN
    SELECT * INTO v_prefs FROM account_platform.notification_preferences
        WHERE account_id = p_account_id;
    IF NOT FOUND OR NOT v_prefs.quiet_hours_enabled THEN
        RETURN FALSE;
    END IF;
    SELECT timezone INTO v_tz FROM account_platform.personal_preferences
        WHERE user_id = p_account_id;
    v_tz := COALESCE(NULLIF(btrim(v_tz), ''), 'Asia/Ho_Chi_Minh');
    v_local := (p_at AT TIME ZONE v_tz)::TIME;
    v_mins := extract(hour FROM v_local)::INTEGER * 60 + extract(minute
        FROM v_local)::INTEGER;
    IF v_prefs.quiet_start_minutes = v_prefs.quiet_end_minutes THEN
        RETURN FALSE;
    ELSIF v_prefs.quiet_start_minutes < v_prefs.quiet_end_minutes THEN
        RETURN v_mins >= v_prefs.quiet_start_minutes AND v_mins < v_prefs.quiet_end_minutes;
    ELSE
        -- Overnight window (e.g. 22:00 -> 06:00).
        RETURN v_mins >= v_prefs.quiet_start_minutes OR v_mins < v_prefs.quiet_end_minutes;
    END IF;
END;
$$;

CREATE FUNCTION app_internal.m09_notification_visible(
    p_session_hash TEXT,
    p_notification_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_ref couple_interaction.notification_refs%ROWTYPE;
    v_res record;
    v_state TEXT;
BEGIN
    IF v_actor IS NULL OR p_notification_id IS NULL THEN
        RETURN FALSE;
    END IF;
    SELECT * INTO v_ref FROM couple_interaction.notification_refs
    WHERE notification_id = p_notification_id AND recipient_id = v_actor;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF NOT app_internal.m09_target_extra_acl(v_actor, v_ref.source_module, v_ref.target_type, v_ref.target_id)
        THEN
        RETURN FALSE;
    END IF;
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_ref.source_module, v_ref.target_type,
        v_ref.target_id);
    IF NOT v_res.allowed_view THEN
        RETURN FALSE;
    END IF;
    IF v_ref.comment_id IS NOT NULL THEN
        SELECT c.state INTO v_state FROM couple_interaction.comments
        c WHERE c.id = v_ref.comment_id;
        IF v_state IS DISTINCT FROM 'active' THEN
            RETURN FALSE;
        END IF;
    END IF;
    RETURN TRUE;
END;
$$;

CREATE FUNCTION app_internal.m09_resolve_notification_link(
    p_session_hash TEXT,
    p_notification_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_ref couple_interaction.notification_refs%ROWTYPE;
    v_res record;
    v_state TEXT;
BEGIN
    IF v_actor IS NULL OR p_notification_id IS NULL THEN
        RETURN jsonb_build_object('available', FALSE);
    END IF;
    SELECT * INTO v_ref FROM couple_interaction.notification_refs
    WHERE notification_id = p_notification_id AND recipient_id = v_actor;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('available', FALSE);
    END IF;
    IF NOT app_internal.m09_target_extra_acl(v_actor, v_ref.source_module, v_ref.target_type, v_ref.target_id)
        THEN
        RETURN jsonb_build_object('available', FALSE);
    END IF;
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_ref.source_module, v_ref.target_type,
        v_ref.target_id);
    IF NOT v_res.allowed_view THEN
        RETURN jsonb_build_object('available', FALSE);
    END IF;
    IF v_ref.comment_id IS NOT NULL THEN
        SELECT c.state INTO v_state FROM couple_interaction.comments
        c WHERE c.id = v_ref.comment_id;
        IF v_state IS DISTINCT FROM 'active' THEN
            RETURN jsonb_build_object('available', FALSE);
        END IF;
    END IF;
    RETURN jsonb_build_object(
        'available', TRUE,
        'href', v_res.link_href,
        'safeLabel', v_res.safe_label,
        'sourceModule', v_ref.source_module,
        'targetType', v_ref.target_type,
        'targetId', v_ref.target_id,
        'commentId', v_ref.comment_id,
        'category', v_ref.category
    );
END;
$$;
