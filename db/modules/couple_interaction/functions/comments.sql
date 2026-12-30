-- Couple Interaction / Comments

CREATE FUNCTION app_internal.m09_comment_json(
    p_viewer UUID,
    p_comment couple_interaction.comments
)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', p_comment.id,
        'sourceModule', p_comment.source_module,
        'targetType', p_comment.target_type,
        'targetId', p_comment.target_id,
        'rootId', p_comment.root_id,
        'replyToCommentId', p_comment.reply_to_comment_id,
        'authorId', p_comment.author_id,
        'authorLabel', app_internal.m09_display_name(p_viewer, p_comment.author_id),
        'isSelf', p_comment.author_id = p_viewer,
        'body', CASE WHEN p_comment.state = 'active' THEN p_comment.body
        ELSE NULL END,
        'state', p_comment.state,
        'isTombstone', p_comment.state <> 'active',
        'tombstoneLabel', CASE WHEN p_comment.state <> 'active' THEN 'Bình luận đã được xóa'
        ELSE NULL END,
        'isEdited', CASE WHEN p_comment.state = 'active' THEN p_comment.is_edited
        ELSE FALSE END,
        'version', p_comment.version,
        'createdAt', p_comment.created_at,
        'updatedAt', p_comment.updated_at,
        'deletedAt', p_comment.deleted_at,
        'replyToAuthorLabel', CASE
        WHEN p_comment.reply_to_comment_id IS NOT NULL THEN (
        SELECT app_internal.m09_display_name(p_viewer, pc.author_id)
        FROM couple_interaction.comments
        pc
        WHERE pc.id = p_comment.reply_to_comment_id
    )
        ELSE NULL
        END,
        'mentions', CASE
        WHEN p_comment.state = 'active' THEN COALESCE((
        SELECT jsonb_agg(m.mentioned_account_id ORDER BY m.created_at)
        FROM couple_interaction.comment_mentions m
        WHERE m.comment_id = p_comment.id
    ), '[]'::JSONB)
        ELSE '[]'::JSONB
        END
    );
$$;

CREATE FUNCTION app_internal.m09_create_comment(
    p_session_hash TEXT,
    p_command UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_body TEXT,
    p_reply_to_comment_id UUID,
    p_mentioned_account_ids UUID[]
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM app_internal.m09_lock_target_space(p_session_hash, p_module, p_target_type, p_target_id);
    RETURN app_internal.m09_create_comment_0409(
        p_session_hash, p_command, p_module, p_target_type, p_target_id,
        p_body, p_reply_to_comment_id, p_mentioned_account_ids
    );
END;
$$;

CREATE FUNCTION app_internal.m09_create_comment_0409(
    p_session_hash TEXT,
    p_command UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_body TEXT,
    p_reply_to_comment_id UUID,
    p_mentioned_account_ids UUID[]
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_res record;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_body TEXT;
    v_now TIMESTAMPTZ;
    v_id UUID := gen_random_uuid();
    v_root_id UUID;
    v_reply_to UUID := NULL;
    v_parent couple_interaction.comments
    %ROWTYPE;
    v_comment couple_interaction.comments
    %ROWTYPE;
    v_event_id UUID;
    v_partner UUID;
    v_partner_res record;
    v_mention_id UUID;
    v_mention_event_id UUID;
    v_event_type TEXT;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL OR p_module IS NULL OR p_target_type IS NULL
        OR p_target_id IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_body IS NULL THEN
        RAISE EXCEPTION 'blank comment' USING ERRCODE = '22023';
    END IF;
    v_body := REPLACE(REPLACE(p_body, E'\r\n', E'\n'), E'\r', E'\n');
    IF length(v_body) > 10000 OR v_body !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'invalid comment body' USING ERRCODE = '22023';
    END IF;

    -- Serialize idempotent retries per (actor, command).
    PERFORM pg_advisory_xact_lock(hashtextextended('m09:cmd:' || v_actor::TEXT || ':' || p_command::TEXT,
        0));

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_module, p_target_type, p_target_id, v_body, p_reply_to_comment_id, COALESCE(
        p_mentioned_account_ids, '{}'::UUID[])
    )::TEXT, 'UTF8')), 'hex');

    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'comment.create'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module,
            p_target_type, p_target_id);
        IF NOT v_res.allowed_view THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO v_comment FROM couple_interaction.comments
        WHERE id = v_prior.result_ref;
        RETURN app_internal.m09_comment_json(v_actor, v_comment);
    END IF;

    -- Re-check source ACL + lifecycle + mode right before insert (BR-M09-12).
    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type,
        p_target_id);
    IF NOT v_res.allowed_view OR NOT v_res.can_comment THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    -- Validate parent/root for replies (strictly 2 display levels, no cross-target reply).
    IF p_reply_to_comment_id IS NOT NULL THEN
        SELECT * INTO v_parent FROM couple_interaction.comments
        WHERE id = p_reply_to_comment_id;
        IF NOT FOUND
            OR v_parent.source_module <> p_module
            OR v_parent.target_type <> p_target_type
            OR v_parent.target_id <> p_target_id
            OR v_parent.state = 'purged' THEN
            RAISE EXCEPTION 'invalid parent comment' USING ERRCODE = '22023';
        END IF;
        v_root_id := v_parent.root_id;
        v_reply_to := v_parent.id;
        v_event_type := 'reply.created';
    ELSE
        v_root_id := v_id;
        v_reply_to := NULL;
        v_event_type := 'comment.created';
    END IF;

    v_now := app_internal.m09_now();

    INSERT INTO couple_interaction.comments
    (
        id, source_module, target_type, target_id, root_id, reply_to_comment_id,
        author_id, body, state, is_edited, version, created_at, updated_at
    ) VALUES (
        v_id, p_module, p_target_type, p_target_id, v_root_id, v_reply_to,
        v_actor, v_body, 'active', FALSE, 1, v_now, v_now
    ) RETURNING * INTO v_comment;

    INSERT INTO couple_interaction.comment_revisions(comment_id, revision, author_id, body,
        created_at)
    VALUES (v_id, 1, v_actor, v_body, v_now);

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M09', 'comment.create', v_fingerprint, v_id);

    -- Deduplicate and authorize mentions (ONLY active partner with allowed_view; never grants access).
    IF p_mentioned_account_ids IS NOT NULL AND cardinality(p_mentioned_account_ids) > 0 THEN
        v_partner := app_internal.m09_active_partner(v_actor);
        IF v_partner IS NOT NULL THEN
            SELECT DISTINCT m_id INTO v_mention_id
            FROM unnest(p_mentioned_account_ids) AS m_id
            WHERE m_id = v_partner;
            IF v_mention_id IS NOT NULL THEN
                SELECT * INTO v_partner_res
                FROM app_internal.m09_resolve_target_for_account(v_partner, NULL, p_module,
                    p_target_type, p_target_id);
                IF v_partner_res.allowed_view THEN
                    INSERT INTO couple_interaction.comment_mentions(comment_id, comment_version,
                        mentioned_account_id, created_at)
                    VALUES (v_id, 1, v_partner, v_now)
                    ON CONFLICT (comment_id, mentioned_account_id) DO NOTHING;

                    v_mention_event_id := gen_random_uuid();
                    INSERT INTO app_internal.outbox(
                        event_id, actor_id, command_id, source_module, source_id, source_revision,
                        event_type
                    ) VALUES (
                        v_mention_event_id, v_actor, p_command, 'M09', v_id, 1,
                        'm09.mention.created'
                    );
                END IF;
            END IF;
        END IF;
    END IF;

    INSERT INTO couple_interaction.activity_events(
        source_module, target_type, target_id, actor_id, event_type, comment_id, occurred_at
    ) VALUES (
        p_module, p_target_type, p_target_id, v_actor, v_event_type, v_id, v_now
    ) RETURNING id INTO v_event_id;

    INSERT INTO app_internal.outbox(
        event_id, actor_id, command_id, source_module, source_id, source_revision, event_type
    ) VALUES (
        v_event_id, v_actor, p_command, 'M09', v_id, 1, 'm09.' || v_event_type
    );

    PERFORM app_internal.m09_audit(
        v_actor, p_command, p_module, p_target_type, p_target_id, v_id,
        v_event_type, 0, 1,
        jsonb_build_object('mode', v_res.mode, 'role', v_res.grant_role, 'rootId', v_root_id), 'ok'
    );

    RETURN app_internal.m09_comment_json(v_actor, v_comment);
END;
$$;

CREATE FUNCTION app_internal.m09_delete_comment(
    p_session_hash TEXT,
    p_command UUID,
    p_comment_id UUID,
    p_expected_version BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_c couple_interaction.comments
    %ROWTYPE;
BEGIN
    SELECT * INTO v_c FROM couple_interaction.comments
    WHERE id = p_comment_id;
    IF FOUND THEN
        PERFORM app_internal.m09_lock_target_space(p_session_hash, v_c.source_module, v_c.target_type,
            v_c.target_id);
    END IF;
    RETURN app_internal.m09_delete_comment_0413(p_session_hash, p_command, p_comment_id,
        p_expected_version);
END;
$$;

CREATE FUNCTION app_internal.m09_delete_comment_0413(
    p_session_hash TEXT,
    p_command UUID,
    p_comment_id UUID,
    p_expected_version BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_comment couple_interaction.comments
    %ROWTYPE;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_res record;
    v_now TIMESTAMPTZ;
    v_new_ver BIGINT;
    v_space UUID;
    v_trash_id UUID := gen_random_uuid();
    v_fingerprint TEXT;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL OR p_comment_id IS NULL
        OR p_expected_version IS NULL OR p_expected_version < 1 THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('m09:cmd:' || v_actor::TEXT || ':' || p_command::TEXT,
        0));

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(p_comment_id, p_expected_version)::TEXT,
        'UTF8')), 'hex');

    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'comment.delete'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        SELECT * INTO v_comment FROM couple_interaction.comments
        WHERE id = p_comment_id;
        SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module,
            v_comment.target_type, v_comment.target_id);
        IF NOT v_res.allowed_view THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        RETURN app_internal.m09_comment_json(v_actor, v_comment);
    END IF;

    SELECT * INTO v_comment FROM couple_interaction.comments
    WHERE id = p_comment_id FOR UPDATE;
    IF NOT FOUND OR v_comment.author_id <> v_actor THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    IF v_comment.state = 'deleted' THEN
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (v_actor, p_command, 'M09', 'comment.delete', v_fingerprint, p_comment_id);
        RETURN app_internal.m09_comment_json(v_actor, v_comment);
    END IF;

    IF v_comment.state = 'purged' OR v_comment.version <> p_expected_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '40001';
    END IF;

    v_now := app_internal.m09_now();
    v_new_ver := v_comment.version + 1;

    SELECT m.space_id INTO v_space
    FROM account_platform.couple_memberships m
    JOIN account_platform.couple_spaces s ON s.id = m.space_id AND s.state = 'active'
    WHERE m.account_id = v_actor
    LIMIT 1;

    INSERT INTO account_platform.trashed_items(
        id, owner_id, space_id, source_module, source_type, source_id, title_key, trashed_at,
        expires_at, state
    ) VALUES (
        v_trash_id, v_actor, v_space, 'M09', 'comment', p_comment_id, 'Bình luận đã xóa',
        v_now, v_now + INTERVAL '30 days', 'trashed'
    );

    UPDATE couple_interaction.comments
    SET state = 'deleted', deleted_at = v_now, deleted_by = v_actor, updated_at = v_now,
        version = v_new_ver, trash_item_id = v_trash_id
    WHERE id = p_comment_id
    RETURNING * INTO v_comment;

    INSERT INTO couple_interaction.activity_events(
        source_module, target_type, target_id, actor_id, event_type, comment_id, occurred_at
    ) VALUES (
        v_comment.source_module, v_comment.target_type, v_comment.target_id, v_actor,
        'comment.deleted', p_comment_id, v_now
    );

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M09', 'comment.delete', v_fingerprint, p_comment_id);

    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module,
        v_comment.target_type, v_comment.target_id);
    PERFORM app_internal.m09_audit(
        v_actor, p_command, v_comment.source_module, v_comment.target_type, v_comment.target_id,
        p_comment_id,
        'comment.deleted', p_expected_version, v_new_ver,
        jsonb_build_object('mode', COALESCE(v_res.mode, 'unavailable'), 'trashItemId', v_trash_id),
        'ok'
    );

    RETURN app_internal.m09_comment_json(v_actor, v_comment);
END;
$$;

CREATE FUNCTION app_internal.m09_edit_comment(
    p_session_hash TEXT,
    p_command UUID,
    p_comment_id UUID,
    p_expected_version BIGINT,
    p_new_body TEXT,
    p_mentioned_account_ids UUID[]
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_c couple_interaction.comments
    %ROWTYPE;
BEGIN
    SELECT * INTO v_c FROM couple_interaction.comments
    WHERE id = p_comment_id;
    IF FOUND THEN
        PERFORM app_internal.m09_lock_target_space(p_session_hash, v_c.source_module, v_c.target_type,
            v_c.target_id);
    END IF;
    RETURN app_internal.m09_edit_comment_0409(
        p_session_hash, p_command, p_comment_id, p_expected_version, p_new_body,
        p_mentioned_account_ids
    );
END;
$$;

CREATE FUNCTION app_internal.m09_edit_comment_0409(
    p_session_hash TEXT,
    p_command UUID,
    p_comment_id UUID,
    p_expected_version BIGINT,
    p_new_body TEXT,
    p_mentioned_account_ids UUID[]
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_body TEXT;
    v_comment couple_interaction.comments
    %ROWTYPE;
    v_res record;
    v_now TIMESTAMPTZ;
    v_new_ver BIGINT;
    v_partner UUID;
    v_partner_res record;
    v_mention_id UUID;
    v_inserted_mention UUID;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL OR p_comment_id IS NULL
        OR p_expected_version IS NULL OR p_expected_version < 1 THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_new_body IS NULL THEN
        RAISE EXCEPTION 'blank comment' USING ERRCODE = '22023';
    END IF;
    v_body := REPLACE(REPLACE(p_new_body, E'\r\n', E'\n'), E'\r', E'\n');
    IF length(v_body) > 10000 OR v_body !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'invalid comment body' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('m09:cmd:' || v_actor::TEXT || ':' || p_command::TEXT,
        0));

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_comment_id, p_expected_version, v_body, COALESCE(p_mentioned_account_ids, '{}'::UUID[])
    )::TEXT, 'UTF8')), 'hex');

    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'comment.edit'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        SELECT * INTO v_comment FROM couple_interaction.comments
        WHERE id = p_comment_id;
        SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module,
            v_comment.target_type, v_comment.target_id);
        IF NOT v_res.allowed_view THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        RETURN app_internal.m09_comment_json(v_actor, v_comment);
    END IF;

    SELECT * INTO v_comment FROM couple_interaction.comments
    WHERE id = p_comment_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    -- Author-only edit (source editor CANNOT edit partner's comment!).
    IF v_comment.author_id <> v_actor THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module,
        v_comment.target_type, v_comment.target_id);
    IF NOT v_res.allowed_view OR NOT v_res.can_comment THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    -- Prevent resurrecting deleted/purged comment and reject stale revisions (QA-09, EX-M09-40).
    IF v_comment.state <> 'active' OR v_comment.version <> p_expected_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '40001';
    END IF;

    v_now := app_internal.m09_now();
    v_new_ver := v_comment.version + 1;

    UPDATE couple_interaction.comments
    SET body = v_body, is_edited = TRUE, version = v_new_ver, updated_at = v_now
    WHERE id = p_comment_id
    RETURNING * INTO v_comment;

    INSERT INTO couple_interaction.comment_revisions(comment_id, revision, author_id, body,
        created_at)
    VALUES (p_comment_id, v_new_ver, v_actor, v_body, v_now);

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M09', 'comment.edit', v_fingerprint, p_comment_id);

    -- Only emit mention notification for a BRAND-NEW authorized mention; never re-ping old mentions (BR-M09-30).
    IF p_mentioned_account_ids IS NOT NULL AND cardinality(p_mentioned_account_ids) > 0 THEN
        v_partner := app_internal.m09_active_partner(v_actor);
        IF v_partner IS NOT NULL THEN
            SELECT DISTINCT m_id INTO v_mention_id
            FROM unnest(p_mentioned_account_ids) AS m_id
            WHERE m_id = v_partner;
            IF v_mention_id IS NOT NULL THEN
                SELECT * INTO v_partner_res
                FROM app_internal.m09_resolve_target_for_account(v_partner, NULL, v_comment.source_module,
                    v_comment.target_type, v_comment.target_id);
                IF v_partner_res.allowed_view THEN
                    INSERT INTO couple_interaction.comment_mentions(comment_id, comment_version,
                        mentioned_account_id, created_at)
                    VALUES (p_comment_id, v_new_ver, v_partner, v_now)
                    ON CONFLICT (comment_id, mentioned_account_id) DO NOTHING
                    RETURNING id INTO v_inserted_mention;

                    IF v_inserted_mention IS NOT NULL THEN
                        INSERT INTO app_internal.outbox(
                            event_id, actor_id, command_id, source_module, source_id,
                            source_revision, event_type
                        ) VALUES (
                            gen_random_uuid(), v_actor, p_command, 'M09', p_comment_id, v_new_ver,
                            'm09.mention.created'
                        );
                    END IF;
                END IF;
            END IF;
        END IF;
    END IF;

    INSERT INTO couple_interaction.activity_events(
        source_module, target_type, target_id, actor_id, event_type, comment_id, occurred_at
    ) VALUES (
        v_comment.source_module, v_comment.target_type, v_comment.target_id, v_actor,
        'comment.edited', p_comment_id, v_now
    );

    PERFORM app_internal.m09_audit(
        v_actor, p_command, v_comment.source_module, v_comment.target_type, v_comment.target_id,
        p_comment_id,
        'comment.edited', p_expected_version, v_new_ver,
        jsonb_build_object('mode', v_res.mode, 'role', v_res.grant_role), 'ok'
    );

    RETURN app_internal.m09_comment_json(v_actor, v_comment);
END;
$$;

CREATE FUNCTION app_internal.m09_list_comments(
    p_session_hash TEXT,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_cursor_created_at TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_cursor_id UUID DEFAULT NULL::UUID,
    p_limit INTEGER DEFAULT 20
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_res record;
    v_lim INTEGER := GREATEST(1, LEAST(COALESCE(p_limit, 20), 100));
    v_roots couple_interaction.comments
    [];
    v_has_more BOOLEAN := FALSE;
    v_items JSONB := '[]'::JSONB;
    v_root couple_interaction.comments
    ;
    v_replies JSONB;
    v_next_cursor JSONB := NULL;
    v_idx INTEGER;
    v_take INTEGER;
BEGIN
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type,
        p_target_id);
    IF NOT v_res.allowed_view THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    SELECT array_agg(c ORDER BY c.created_at ASC, c.id ASC) INTO v_roots
    FROM (
        SELECT * FROM couple_interaction.comments
        c
        WHERE c.source_module = p_module
        AND c.target_type = p_target_type
        AND c.target_id = p_target_id
        AND c.root_id = c.id
        AND (
        p_cursor_created_at IS NULL
        OR (c.created_at, c.id) > (p_cursor_created_at, p_cursor_id)
    )
        ORDER BY c.created_at ASC, c.id ASC
        LIMIT v_lim + 1
    ) c;

    IF v_roots IS NULL THEN
        RETURN jsonb_build_object('comments', '[]'::JSONB, 'nextCursor', NULL);
    END IF;

    IF array_length(v_roots, 1) > v_lim THEN
        v_has_more := TRUE;
        v_take := v_lim;
    ELSE
        v_take := array_length(v_roots, 1);
    END IF;

    FOR v_idx IN 1..v_take LOOP
        v_root := v_roots[v_idx];
        SELECT COALESCE(jsonb_agg(app_internal.m09_comment_json(v_actor, r)
            ORDER BY r.created_at ASC, r.id ASC), '[]'::JSONB)
        INTO v_replies
        FROM couple_interaction.comments
        r
        WHERE r.root_id = v_root.id AND r.id <> v_root.id;

        v_items := v_items || jsonb_build_array(
            app_internal.m09_comment_json(v_actor, v_root) || jsonb_build_object('replies',
            v_replies)
        );
    END LOOP;

    IF v_has_more THEN
        v_root := v_roots[v_take];
        v_next_cursor := jsonb_build_object('createdAt', v_root.created_at, 'id', v_root.id);
    END IF;

    RETURN jsonb_build_object('comments', v_items, 'nextCursor', v_next_cursor);
END;
$$;

CREATE FUNCTION app_internal.m09_mention_candidates(
    p_session_hash TEXT,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_res record;
    v_partner UUID;
    v_partner_res record;
BEGIN
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type,
        p_target_id);
    IF NOT v_res.allowed_view OR NOT v_res.can_comment THEN
        RETURN '[]'::JSONB;
    END IF;
    v_partner := app_internal.m09_active_partner(v_actor);
    IF v_partner IS NULL THEN
        RETURN '[]'::JSONB;
    END IF;
    SELECT * INTO v_partner_res
    FROM app_internal.m09_resolve_target_for_account(v_partner, NULL, p_module, p_target_type,
        p_target_id);
    IF NOT v_partner_res.allowed_view THEN
        RETURN '[]'::JSONB;
    END IF;
    RETURN jsonb_build_array(jsonb_build_object(
        'accountId', v_partner,
        'displayName', app_internal.m09_display_name(v_actor, v_partner)
    ));
END;
$$;

CREATE FUNCTION app_internal.m09_restore_comment(
    p_session_hash TEXT,
    p_command UUID,
    p_trash_id UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_res UUID;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL OR p_trash_id IS NULL THEN
        RAISE EXCEPTION 'invalid restore' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('m09:cmd:' || v_actor::TEXT || ':' || p_command::TEXT,
        0));
    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(p_trash_id)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'trash.comment.restore'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN v_prior.result_ref;
    END IF;

    UPDATE account_platform.trashed_items
    SET state = 'restored'
    WHERE id = p_trash_id
        AND owner_id = v_actor
        AND source_module = 'M09'
        AND source_type = 'comment'
        AND state = 'trashed'
    RETURNING source_id INTO v_res;

    IF v_res IS NULL THEN
        RAISE EXCEPTION 'item not available' USING ERRCODE = '23505';
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M09', 'trash.comment.restore', v_fingerprint, v_res);
    RETURN v_res;
END;
$$;

CREATE FUNCTION app_internal.m09_search_comments(
    p_session_hash TEXT,
    p_query TEXT,
    p_source_module TEXT DEFAULT NULL::TEXT,
    p_author_id UUID DEFAULT NULL::UUID,
    p_date_from DATE DEFAULT NULL::DATE,
    p_date_to DATE DEFAULT NULL::DATE,
    p_cursor_created_at TIMESTAMP WITH TIME ZONE DEFAULT NULL::TIMESTAMP WITH TIME ZONE,
    p_cursor_id UUID DEFAULT NULL::UUID,
    p_limit INTEGER DEFAULT 20
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_lim INTEGER := GREATEST(1, LEAST(COALESCE(p_limit, 20), 50));
    v_q TEXT := btrim(COALESCE(p_query, ''));
    v_comment couple_interaction.comments
    %ROWTYPE;
    v_res record;
    v_items JSONB := '[]'::JSONB;
    v_facets JSONB := '{}'::JSONB;
    v_total BIGINT := 0;
    v_has_more BOOLEAN := FALSE;
    v_last_at TIMESTAMPTZ := NULL;
    v_last_id UUID := NULL;
    v_emitted INTEGER := 0;
    v_cur_mod_cnt INTEGER;
BEGIN
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF length(v_q) > 200 THEN
        RAISE EXCEPTION 'query too long' USING ERRCODE = '22023';
    END IF;
    IF p_source_module IS NOT NULL AND p_source_module !~ '^M0[1-8]$' THEN
        RAISE EXCEPTION 'invalid module filter' USING ERRCODE = '22023';
    END IF;

    -- Totals & facets across ALL authorized matching rows (no premature LIMIT cap).
    FOR v_comment IN
    SELECT c.* FROM couple_interaction.comments
    c
    WHERE c.state = 'active'
        AND (p_source_module IS NULL OR c.source_module = p_source_module)
        AND (p_author_id IS NULL OR c.author_id = p_author_id)
        AND (p_date_from IS NULL OR c.created_at::DATE >= p_date_from)
        AND (p_date_to IS NULL OR c.created_at::DATE <= p_date_to)
        AND (v_q = '' OR strpos(lower(c.body), lower(v_q)) > 0)
    ORDER BY c.created_at DESC, c.id DESC
    LOOP
        SELECT * INTO v_res
        FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type,
            v_comment.target_id);
        IF NOT v_res.allowed_view THEN
            CONTINUE;
        END IF;
        v_total := v_total + 1;
        v_cur_mod_cnt := COALESCE((v_facets ->> v_comment.source_module)::INTEGER, 0) + 1;
        v_facets := jsonb_set(v_facets, ARRAY[v_comment.source_module], to_jsonb(v_cur_mod_cnt));
    END LOOP;

    -- Keyset-paginated slice with cursor directly in WHERE clause.
    FOR v_comment IN
    SELECT c.* FROM couple_interaction.comments
    c
    WHERE c.state = 'active'
        AND (p_source_module IS NULL OR c.source_module = p_source_module)
        AND (p_author_id IS NULL OR c.author_id = p_author_id)
        AND (p_date_from IS NULL OR c.created_at::DATE >= p_date_from)
        AND (p_date_to IS NULL OR c.created_at::DATE <= p_date_to)
        AND (v_q = '' OR strpos(lower(c.body), lower(v_q)) > 0)
        AND (
        p_cursor_created_at IS NULL
        OR (c.created_at, c.id) < (p_cursor_created_at, p_cursor_id)
    )
    ORDER BY c.created_at DESC, c.id DESC
    LOOP
        SELECT * INTO v_res
        FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type,
            v_comment.target_id);
        IF NOT v_res.allowed_view THEN
            CONTINUE;
        END IF;

        IF v_emitted >= v_lim THEN
            v_has_more := TRUE;
            EXIT;
        END IF;

        v_items := v_items || jsonb_build_array(jsonb_build_object(
            'id', v_comment.id,
            'sourceModule', v_comment.source_module,
            'targetType', v_comment.target_type,
            'targetId', v_comment.target_id,
            'safeLabel', v_res.safe_label,
            'linkHref', v_res.link_href,
            'authorId', v_comment.author_id,
            'authorLabel', app_internal.m09_display_name(v_actor, v_comment.author_id),
            'snippet', LEFT(v_comment.body, 220),
            'isEdited', v_comment.is_edited,
            'createdAt', v_comment.created_at
        ));
        v_emitted := v_emitted + 1;
        v_last_at := v_comment.created_at;
        v_last_id := v_comment.id;
    END LOOP;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'facets', v_facets,
        'nextCursor', CASE WHEN v_has_more THEN jsonb_build_object('createdAt', v_last_at, 'id',
        v_last_id) ELSE NULL END
    );
END;
$_$;
