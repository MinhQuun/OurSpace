-- Couple Interaction / Portability

CREATE FUNCTION app_internal.m09_apply_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_checked TIMESTAMPTZ;
    v_comment couple_interaction.comments
    %ROWTYPE;
    v_res record;
BEGIN
    IF NEW.state = OLD.state THEN
        RETURN NEW;
    END IF;
    IF OLD.state <> 'trashed' OR NEW.state NOT IN ('restored', 'purged') THEN
        RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
    END IF;
    SELECT * INTO v_comment FROM couple_interaction.comments
    WHERE id = OLD.source_id AND author_id = OLD.owner_id
    FOR UPDATE;
    IF NOT FOUND OR v_comment.state <> 'deleted' THEN
        RAISE EXCEPTION 'comment unavailable' USING ERRCODE = '23505';
    END IF;

    v_checked := app_internal.m09_now();

    IF NEW.state = 'purged' THEN
        IF v_checked < GREATEST(OLD.expires_at, OLD.trashed_at + INTERVAL '720 hours') THEN
            RAISE EXCEPTION 'retention active' USING ERRCODE = '23505';
        END IF;
        -- Scrub personal deleted text while keeping row ID as tombstone if child replies exist.
        PERFORM set_config('app.m09_purge_scrub', '1', TRUE);
        UPDATE couple_interaction.comment_revisions SET body = '' WHERE comment_id = v_comment.id;
        UPDATE couple_interaction.comments
        SET body = '', state = 'purged', updated_at = v_checked, version = version + 1
        WHERE id = v_comment.id;
        PERFORM app_internal.m09_audit(
            OLD.owner_id, NULL, v_comment.source_module, v_comment.target_type, v_comment.target_id,
            v_comment.id, 'comment.purged', v_comment.version, v_comment.version + 1,
            jsonb_build_object('trashItemId', OLD.id), 'ok'
        );
        RETURN NEW;
    END IF;

    -- Restore path: must be within 30-day window AND source must still exist & permit author to comment.
    IF v_checked >= OLD.expires_at THEN
        RAISE EXCEPTION 'restore expired' USING ERRCODE = '23505';
    END IF;

    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target_for_account(OLD.owner_id, NULL, v_comment.source_module,
        v_comment.target_type, v_comment.target_id);
    IF NOT v_res.allowed_view OR NOT v_res.can_comment
        OR NOT app_internal.m09_target_extra_acl(OLD.owner_id, v_comment.source_module, v_comment.target_type,
        v_comment.target_id) THEN
        RAISE EXCEPTION 'source unavailable or denied' USING ERRCODE = '42501';
    END IF;

    UPDATE couple_interaction.comments
    SET state = 'active', deleted_at = NULL, deleted_by = NULL, updated_at = v_checked,
        version = version + 1
    WHERE id = v_comment.id;

    -- Record activity event for audit only; NEVER emit m09.comment.created notification on restore!
    INSERT INTO couple_interaction.activity_events(
        source_module, target_type, target_id, actor_id, event_type, comment_id, occurred_at
    ) VALUES (
        v_comment.source_module, v_comment.target_type, v_comment.target_id, OLD.owner_id,
        'comment.restored', v_comment.id, v_checked
    );

    PERFORM app_internal.m09_audit(
        OLD.owner_id, NULL, v_comment.source_module, v_comment.target_type, v_comment.target_id,
        v_comment.id, 'comment.restored', v_comment.version, v_comment.version + 1,
        jsonb_build_object('mode', v_res.mode, 'trashItemId', OLD.id), 'ok'
    );
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.m09_backup_create(p_session_hash TEXT, p_command UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_prior app_internal.command_receipts%ROWTYPE;
    v_snap_id UUID := gen_random_uuid();
    v_manifest JSONB;
    v_hash TEXT;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'backup.create' THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object('id', v_prior.result_ref);
    END IF;

    v_manifest := jsonb_build_object(
        'schema', 'ourspace.m09.backup.v1',
        'comments', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'id', c.id, 'sourceModule', c.source_module, 'targetType', c.target_type, 'targetId', c.target_id,
        'rootId', c.root_id, 'replyToCommentId', c.reply_to_comment_id, 'authorId', c.author_id,
        'state', c.state, 'version', c.version, 'trashItemId', c.trash_item_id
    ) ORDER BY c.created_at ASC, c.id ASC)
        FROM couple_interaction.comments
        c WHERE c.author_id = v_actor
    ), '[]'::JSONB),
        'reactions', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'id', r.id, 'sourceModule', r.source_module, 'targetType', r.target_type, 'targetId', r.target_id,
        'reactionType', r.reaction_type, 'isActive', r.is_active, 'version', r.version
    ) ORDER BY r.created_at ASC, r.id ASC)
        FROM couple_interaction.reactions r WHERE r.actor_id = v_actor
    ), '[]'::JSONB),
        'settings', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'sourceModule', s.source_module, 'targetType', s.target_type, 'targetId', s.target_id,
        'mode', s.mode, 'version', s.version
    ) ORDER BY s.source_module, s.target_type, s.target_id)
        FROM couple_interaction.target_settings s WHERE s.updated_by = v_actor
    ), '[]'::JSONB)
    );
    v_hash := encode(sha256(convert_to(v_manifest::TEXT, 'UTF8')), 'hex');

    INSERT INTO couple_interaction.backup_snapshots(id, owner_id, manifest, content_hash)
    VALUES (v_snap_id, v_actor, v_manifest, v_hash);

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M09', 'backup.create', v_hash, v_snap_id);

    RETURN jsonb_build_object(
        'id', v_snap_id,
        'contentHash', v_hash,
        'commentCount', jsonb_array_length(v_manifest->'comments'),
        'reactionCount', jsonb_array_length(v_manifest->'reactions'),
        'settingCount', jsonb_array_length(v_manifest->'settings')
    );
END;
$$;

CREATE FUNCTION app_internal.m09_create_export(p_session_hash TEXT, p_command UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_prior app_internal.command_receipts%ROWTYPE;
    v_view JSONB;
    v_hash TEXT;
    v_job_id UUID := gen_random_uuid();
    v_manifest JSONB;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'export.create' THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object('id', v_prior.result_ref);
    END IF;

    v_view := app_internal.m09_export_view(p_session_hash);
    v_hash := encode(sha256(convert_to(v_view::TEXT, 'UTF8')), 'hex');
    v_manifest := jsonb_build_object(
        'commentCount', jsonb_array_length(v_view->'comments'),
        'reactionCount', jsonb_array_length(v_view->'reactions')
    );

    INSERT INTO couple_interaction.export_requests(id, owner_id, state, manifest, content_hash)
    VALUES (v_job_id, v_actor, 'ready', v_manifest, v_hash);

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M09', 'export.create', v_hash, v_job_id);

    RETURN jsonb_build_object('id', v_job_id, 'manifest', v_manifest, 'contentHash', v_hash);
END;
$$;

CREATE FUNCTION app_internal.m09_export_view(p_session_hash TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_comment couple_interaction.comments
    %ROWTYPE;
    v_reaction couple_interaction.reactions%ROWTYPE;
    v_res record;
    v_comments JSONB := '[]'::JSONB;
    v_reactions JSONB := '[]'::JSONB;
BEGIN
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    FOR v_comment IN
    SELECT * FROM couple_interaction.comments
    c
    WHERE c.state = 'active'
    ORDER BY c.created_at ASC, c.id ASC
    LOOP
        SELECT * INTO v_res
        FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type,
            v_comment.target_id);
        IF NOT v_res.allowed_view OR NOT app_internal.m09_target_extra_acl(v_actor, v_comment.source_module,
            v_comment.target_type, v_comment.target_id) THEN
            CONTINUE;
        END IF;
        v_comments := v_comments || jsonb_build_array(jsonb_build_object(
            'id', v_comment.id,
            'sourceModule', v_comment.source_module,
            'targetType', v_comment.target_type,
            'targetId', v_comment.target_id,
            'rootId', v_comment.root_id,
            'replyToCommentId', v_comment.reply_to_comment_id,
            'authorId', v_comment.author_id,
            'body', v_comment.body,
            'isEdited', v_comment.is_edited,
            'version', v_comment.version,
            'createdAt', v_comment.created_at
        ));
    END LOOP;

    FOR v_reaction IN
    SELECT * FROM couple_interaction.reactions r
    WHERE r.is_active
    ORDER BY r.created_at ASC, r.id ASC
    LOOP
        SELECT * INTO v_res
        FROM app_internal.m09_resolve_target(p_session_hash, v_reaction.source_module, v_reaction.target_type,
            v_reaction.target_id);
        IF NOT v_res.allowed_view OR NOT app_internal.m09_target_extra_acl(v_actor, v_reaction.source_module,
            v_reaction.target_type, v_reaction.target_id) THEN
            CONTINUE;
        END IF;
        v_reactions := v_reactions || jsonb_build_array(jsonb_build_object(
            'id', v_reaction.id,
            'sourceModule', v_reaction.source_module,
            'targetType', v_reaction.target_type,
            'targetId', v_reaction.target_id,
            'actorId', v_reaction.actor_id,
            'reactionType', v_reaction.reaction_type,
            'version', v_reaction.version,
            'updatedAt', v_reaction.updated_at
        ));
    END LOOP;

    RETURN jsonb_build_object(
        'schema', 'ourspace.m09.export.v1',
        'comments', v_comments,
        'reactions', v_reactions
    );
END;
$$;

CREATE FUNCTION app_internal.m09_list_backups(p_session_hash TEXT)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', b.id,
        'contentHash', b.content_hash,
        'commentCount', jsonb_array_length(COALESCE(b.manifest->'comments', '[]'::JSONB)),
        'reactionCount', jsonb_array_length(COALESCE(b.manifest->'reactions', '[]'::JSONB)),
        'settingCount', jsonb_array_length(COALESCE(b.manifest->'settings', '[]'::JSONB)),
        'createdAt', b.created_at
    ) ORDER BY b.created_at DESC, b.id DESC), '[]'::JSONB)
    FROM couple_interaction.backup_snapshots b
    WHERE b.owner_id = app_internal.session_actor(p_session_hash);
$$;

CREATE FUNCTION app_internal.m09_list_exports(p_session_hash TEXT)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', e.id,
        'state', e.state,
        'manifest', e.manifest,
        'createdAt', e.created_at
    ) ORDER BY e.created_at DESC, e.id DESC), '[]'::JSONB)
    FROM couple_interaction.export_requests e
    WHERE e.owner_id = app_internal.session_actor(p_session_hash);
$$;

CREATE FUNCTION app_internal.m09_list_trash(p_session_hash TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_now TIMESTAMPTZ := app_internal.m09_now();
    v_row record;
    v_res record;
    v_items JSONB := '[]'::JSONB;
BEGIN
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    FOR v_row IN
    SELECT t.id AS trash_id, t.source_id AS comment_id, t.trashed_at, t.expires_at,
        c.source_module, c.target_type, c.target_id, c.version, c.state
    FROM account_platform.trashed_items t
    JOIN couple_interaction.comments
    c ON c.id = t.source_id
    WHERE t.owner_id = v_actor
        AND t.source_module = 'M09'
        AND t.source_type = 'comment'
        AND t.state = 'trashed'
        AND t.expires_at > v_now
    ORDER BY t.trashed_at DESC, t.id DESC
    LOOP
        SELECT * INTO v_res
        FROM app_internal.m09_resolve_target(p_session_hash, v_row.source_module, v_row.target_type,
            v_row.target_id);
        v_items := v_items || jsonb_build_array(jsonb_build_object(
            'trashId', v_row.trash_id,
            'commentId', v_row.comment_id,
            'sourceModule', v_row.source_module,
            'targetType', v_row.target_type,
            'targetId', v_row.target_id,
            'safeLabel', CASE WHEN v_res.allowed_view THEN v_res.safe_label
            ELSE 'Nguồn không khả dụng' END,
            'canRestore', (v_res.allowed_view AND v_res.can_comment),
            'trashedAt', v_row.trashed_at,
            'expiresAt', v_row.expires_at
        ));
    END LOOP;
    RETURN jsonb_build_object('items', v_items);
END;
$$;

CREATE FUNCTION app_internal.m09_read_export(p_session_hash TEXT, p_job_id UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_job couple_interaction.export_requests%ROWTYPE;
    v_view JSONB;
    v_hash TEXT;
BEGIN
    IF v_actor IS NULL OR p_job_id IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_job FROM couple_interaction.export_requests WHERE id = p_job_id
        AND owner_id = v_actor;
    IF NOT FOUND OR v_job.state <> 'ready' THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    -- Recompute live ACL-filtered view and compare hash: fail closed if access/state changed!
    v_view := app_internal.m09_export_view(p_session_hash);
    v_hash := encode(sha256(convert_to(v_view::TEXT, 'UTF8')), 'hex');
    IF v_hash <> v_job.content_hash THEN
        RAISE EXCEPTION 'export scope changed' USING ERRCODE = '42501';
    END IF;
    RETURN v_view || jsonb_build_object('exportId', v_job.id, 'exportedAt', app_internal.m09_now());
END;
$$;

CREATE FUNCTION app_internal.m09_restore_backup(
    p_session_hash TEXT,
    p_command UUID,
    p_snapshot_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_prior app_internal.command_receipts%ROWTYPE;
    v_snap couple_interaction.backup_snapshots%ROWTYPE;
    v_item JSONB;
    v_restored INTEGER := 0;
    v_skipped INTEGER := 0;
    v_comment_id UUID;
    v_req_hash TEXT;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL OR p_snapshot_id IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    v_req_hash := encode(sha256(convert_to(p_snapshot_id::TEXT, 'UTF8')), 'hex');

    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'backup.restore'
            OR v_prior.request_hash <> v_req_hash THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object('snapshotId', v_prior.result_ref, 'replayed', TRUE);
    END IF;

    SELECT * INTO v_snap FROM couple_interaction.backup_snapshots WHERE id = p_snapshot_id
        AND owner_id = v_actor;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    IF encode(sha256(convert_to(v_snap.manifest::TEXT, 'UTF8')), 'hex') <> v_snap.content_hash THEN
        RAISE EXCEPTION 'backup corrupted' USING ERRCODE = '22023';
    END IF;

    FOR v_item IN SELECT value FROM jsonb_array_elements(COALESCE(v_snap.manifest->'comments', '[]'::JSONB))
        LOOP
        v_comment_id := (v_item->>'id')::UUID;
        IF (v_item->>'state') = 'active' AND EXISTS (
            SELECT 1 FROM couple_interaction.comments
            c
            JOIN account_platform.trashed_items t ON t.id = c.trash_item_id
            AND t.state = 'trashed'
            WHERE c.id = v_comment_id AND c.author_id = v_actor AND c.state = 'deleted'
            AND t.expires_at > app_internal.m09_now()
        ) THEN
            BEGIN
                UPDATE account_platform.trashed_items t
                SET state = 'restored'
                FROM couple_interaction.comments
                c
                WHERE c.id = v_comment_id AND t.id = c.trash_item_id
                    AND t.state = 'trashed';
                v_restored := v_restored + 1;
            EXCEPTION
                WHEN SQLSTATE '42501' OR SQLSTATE '23505' THEN
                    v_skipped := v_skipped + 1;
                END;
            ELSE
                v_skipped := v_skipped + 1;
            END IF;
        END LOOP;

        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (v_actor, p_command, 'M09', 'backup.restore', v_req_hash, p_snapshot_id);

        RETURN jsonb_build_object(
            'snapshotId', p_snapshot_id,
            'restoredCount', v_restored,
            'skippedCount', v_skipped
        );
    END;
$$;
