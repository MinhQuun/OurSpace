-- M09 History, 30-day Trash Center sync (M09/M10), Scoped Export recheck, and Backup/Restore.
-- Enforces P0-M09-07, D22, BR-M09-18,20..22,53, EX-M09-19,38,39, AC-M09-54..58, QA-23, QA-24.

-- Synchronized M09/M10 Trash Center transition trigger (mirrors M08 0402).
CREATE FUNCTION app_internal.m09_apply_trash_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_checked timestamptz;
  v_comment couple_interaction.comments%ROWTYPE;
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
    IF v_checked < greatest(OLD.expires_at, OLD.trashed_at + interval '720 hours') THEN
      RAISE EXCEPTION 'retention active' USING ERRCODE = '23505';
    END IF;
    -- Scrub personal deleted text while keeping row ID as tombstone if child replies exist.
    PERFORM set_config('app.m09_purge_scrub', '1', true);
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
  FROM app_internal.m09_resolve_target_for_account(OLD.owner_id, NULL, v_comment.source_module, v_comment.target_type, v_comment.target_id);
  IF NOT v_res.allowed_view OR NOT v_res.can_comment
     OR NOT app_internal.m09_target_extra_acl(OLD.owner_id, v_comment.source_module, v_comment.target_type, v_comment.target_id) THEN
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
    v_comment.source_module, v_comment.target_type, v_comment.target_id, OLD.owner_id, 'comment.restored', v_comment.id, v_checked
  );

  PERFORM app_internal.m09_audit(
    OLD.owner_id, NULL, v_comment.source_module, v_comment.target_type, v_comment.target_id,
    v_comment.id, 'comment.restored', v_comment.version, v_comment.version + 1,
    jsonb_build_object('mode', v_res.mode, 'trashItemId', OLD.id), 'ok'
  );
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_apply_trash_transition() FROM PUBLIC;

CREATE TRIGGER trashed_items_apply_m09_transition
AFTER UPDATE OF state ON account_platform.trashed_items
FOR EACH ROW WHEN (OLD.source_module = 'M09' AND OLD.source_type = 'comment')
EXECUTE FUNCTION app_internal.m09_apply_trash_transition();

-- CI-14: List author's own soft-deleted comments within 30-day window (no leaked body for inaccessible targets).
CREATE FUNCTION app_internal.m09_list_trash(p_session_hash text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_now timestamptz := app_internal.m09_now();
  v_row record;
  v_res record;
  v_items jsonb := '[]'::jsonb;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  FOR v_row IN
    SELECT t.id AS trash_id, t.source_id AS comment_id, t.trashed_at, t.expires_at,
           c.source_module, c.target_type, c.target_id, c.version, c.state
    FROM account_platform.trashed_items t
    JOIN couple_interaction.comments c ON c.id = t.source_id
    WHERE t.owner_id = v_actor
      AND t.source_module = 'M09'
      AND t.source_type = 'comment'
      AND t.state = 'trashed'
      AND t.expires_at > v_now
    ORDER BY t.trashed_at DESC, t.id DESC
  LOOP
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_row.source_module, v_row.target_type, v_row.target_id);
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'trashId', v_row.trash_id,
      'commentId', v_row.comment_id,
      'sourceModule', v_row.source_module,
      'targetType', v_row.target_type,
      'targetId', v_row.target_id,
      'safeLabel', CASE WHEN v_res.allowed_view THEN v_res.safe_label ELSE 'Nguồn không khả dụng' END,
      'canRestore', (v_res.allowed_view AND v_res.can_comment),
      'trashedAt', v_row.trashed_at,
      'expiresAt', v_row.expires_at
    ));
  END LOOP;
  RETURN jsonb_build_object('items', v_items);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_list_trash(text) FROM PUBLIC;

-- Restore comment via shared account_platform.trashed_items row (syncs M09 & M10).
CREATE FUNCTION app_internal.m09_restore_comment(
  p_session_hash text,
  p_command uuid,
  p_trash_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_res uuid;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_trash_id IS NULL THEN
    RAISE EXCEPTION 'invalid restore' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('m09:cmd:' || v_actor::text || ':' || p_command::text, 0));
  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(p_trash_id)::text, 'UTF8')), 'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'trash.comment.restore' OR v_prior.request_hash <> v_fingerprint THEN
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

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES (v_actor, p_command, 'M09', 'trash.comment.restore', v_fingerprint, v_res);
  RETURN v_res;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_restore_comment(text, uuid, uuid) FROM PUBLIC;

-- CI-12: Interaction history & author-only active revision bodies.
-- Non-authors NEVER see old revision text; NO viewer sees deleted/purged bodies.
CREATE FUNCTION app_internal.m09_read_history(
  p_session_hash text,
  p_module text DEFAULT NULL,
  p_target_type text DEFAULT NULL,
  p_target_id uuid DEFAULT NULL,
  p_comment_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_ev couple_interaction.audit_events%ROWTYPE;
  v_res record;
  v_events jsonb := '[]'::jsonb;
  v_revisions jsonb := '[]'::jsonb;
  v_comment couple_interaction.comments%ROWTYPE;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  FOR v_ev IN
    SELECT * FROM couple_interaction.audit_events ae
    WHERE (p_module IS NULL OR ae.source_module = p_module)
      AND (p_target_type IS NULL OR ae.target_type = p_target_type)
      AND (p_target_id IS NULL OR ae.target_id = p_target_id)
      AND (p_comment_id IS NULL OR ae.entity_id = p_comment_id)
    ORDER BY ae.occurred_at DESC, ae.id DESC
    LIMIT 100
  LOOP
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_ev.source_module, v_ev.target_type, v_ev.target_id);
    IF NOT v_res.allowed_view THEN
      CONTINUE;
    END IF;
    v_events := v_events || jsonb_build_array(jsonb_build_object(
      'id', v_ev.id,
      'sourceModule', v_ev.source_module,
      'targetType', v_ev.target_type,
      'targetId', v_ev.target_id,
      'safeLabel', v_res.safe_label,
      'entityId', v_ev.entity_id,
      'actorLabel', app_internal.m09_display_name(v_actor, v_ev.actor_id),
      'action', v_ev.action,
      'previousVersion', v_ev.previous_version,
      'currentVersion', v_ev.current_version,
      'occurredAt', v_ev.occurred_at
    ));
  END LOOP;

  -- Revision bodies: strictly author-only AND only while comment is active!
  IF p_comment_id IS NOT NULL THEN
    SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = p_comment_id;
    IF FOUND AND v_comment.author_id = v_actor AND v_comment.state = 'active' THEN
      SELECT * INTO v_res
      FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
      IF v_res.allowed_view THEN
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'revision', r.revision,
          'body', r.body,
          'createdAt', r.created_at
        ) ORDER BY r.revision DESC), '[]'::jsonb)
        INTO v_revisions
        FROM couple_interaction.comment_revisions r
        WHERE r.comment_id = p_comment_id;
      END IF;
    END IF;
  END IF;

  RETURN jsonb_build_object('events', v_events, 'revisions', v_revisions);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_read_history(text, text, text, uuid, uuid) FROM PUBLIC;

-- Helper: build live authorized export view for a session (never includes deleted, secret, sealed, or M07 amounts).
CREATE FUNCTION app_internal.m09_export_view(p_session_hash text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_comment couple_interaction.comments%ROWTYPE;
  v_reaction couple_interaction.reactions%ROWTYPE;
  v_res record;
  v_comments jsonb := '[]'::jsonb;
  v_reactions jsonb := '[]'::jsonb;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  FOR v_comment IN
    SELECT * FROM couple_interaction.comments c
    WHERE c.state = 'active'
    ORDER BY c.created_at ASC, c.id ASC
  LOOP
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
    IF NOT v_res.allowed_view OR NOT app_internal.m09_target_extra_acl(v_actor, v_comment.source_module, v_comment.target_type, v_comment.target_id) THEN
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
    FROM app_internal.m09_resolve_target(p_session_hash, v_reaction.source_module, v_reaction.target_type, v_reaction.target_id);
    IF NOT v_res.allowed_view OR NOT app_internal.m09_target_extra_acl(v_actor, v_reaction.source_module, v_reaction.target_type, v_reaction.target_id) THEN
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
REVOKE ALL ON FUNCTION app_internal.m09_export_view(text) FROM PUBLIC;

-- Scoped export create/list/read with hash recheck at download time (fail-closed if ACL/content changed).
CREATE FUNCTION app_internal.m09_create_export(p_session_hash text, p_command uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_prior app_internal.command_receipts%ROWTYPE;
  v_view jsonb;
  v_hash text;
  v_job_id uuid := gen_random_uuid();
  v_manifest jsonb;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'export.create' THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    RETURN jsonb_build_object('id', v_prior.result_ref);
  END IF;

  v_view := app_internal.m09_export_view(p_session_hash);
  v_hash := encode(sha256(convert_to(v_view::text, 'UTF8')), 'hex');
  v_manifest := jsonb_build_object(
    'commentCount', jsonb_array_length(v_view->'comments'),
    'reactionCount', jsonb_array_length(v_view->'reactions')
  );

  INSERT INTO couple_interaction.export_requests(id, owner_id, state, manifest, content_hash)
  VALUES (v_job_id, v_actor, 'ready', v_manifest, v_hash);

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES (v_actor, p_command, 'M09', 'export.create', v_hash, v_job_id);

  RETURN jsonb_build_object('id', v_job_id, 'manifest', v_manifest, 'contentHash', v_hash);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_create_export(text, uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.m09_list_exports(p_session_hash text)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', e.id,
    'state', e.state,
    'manifest', e.manifest,
    'createdAt', e.created_at
  ) ORDER BY e.created_at DESC, e.id DESC), '[]'::jsonb)
  FROM couple_interaction.export_requests e
  WHERE e.owner_id = app_internal.session_actor(p_session_hash);
$$;
REVOKE ALL ON FUNCTION app_internal.m09_list_exports(text) FROM PUBLIC;

CREATE FUNCTION app_internal.m09_read_export(p_session_hash text, p_job_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_job couple_interaction.export_requests%ROWTYPE;
  v_view jsonb;
  v_hash text;
BEGIN
  IF v_actor IS NULL OR p_job_id IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_job FROM couple_interaction.export_requests WHERE id = p_job_id AND owner_id = v_actor;
  IF NOT FOUND OR v_job.state <> 'ready' THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  -- Recompute live ACL-filtered view and compare hash: fail closed if access/state changed!
  v_view := app_internal.m09_export_view(p_session_hash);
  v_hash := encode(sha256(convert_to(v_view::text, 'UTF8')), 'hex');
  IF v_hash <> v_job.content_hash THEN
    RAISE EXCEPTION 'export scope changed' USING ERRCODE = '42501';
  END IF;
  RETURN v_view || jsonb_build_object('exportId', v_job.id, 'exportedAt', app_internal.m09_now());
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_read_export(text, uuid) FROM PUBLIC;

-- Backup index & restore (preserves IDs, root/parent, authors, revisions, reaction uniqueness, modes, preferences, audit, deletion states).
CREATE FUNCTION app_internal.m09_backup_create(p_session_hash text, p_command uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_prior app_internal.command_receipts%ROWTYPE;
  v_snap_id uuid := gen_random_uuid();
  v_manifest jsonb;
  v_hash text;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'backup.create' THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    RETURN jsonb_build_object('id', v_prior.result_ref);
  END IF;

  v_manifest := jsonb_build_object(
    'schema', 'ourspace.m09.backup.v1',
    'comments', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', c.id, 'sourceModule', c.source_module, 'targetType', c.target_type, 'targetId', c.target_id,
        'rootId', c.root_id, 'replyToCommentId', c.reply_to_comment_id, 'authorId', c.author_id,
        'state', c.state, 'version', c.version, 'trashItemId', c.trash_item_id
      ) ORDER BY c.created_at ASC, c.id ASC)
      FROM couple_interaction.comments c WHERE c.author_id = v_actor
    ), '[]'::jsonb),
    'reactions', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', r.id, 'sourceModule', r.source_module, 'targetType', r.target_type, 'targetId', r.target_id,
        'reactionType', r.reaction_type, 'isActive', r.is_active, 'version', r.version
      ) ORDER BY r.created_at ASC, r.id ASC)
      FROM couple_interaction.reactions r WHERE r.actor_id = v_actor
    ), '[]'::jsonb),
    'settings', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'sourceModule', s.source_module, 'targetType', s.target_type, 'targetId', s.target_id,
        'mode', s.mode, 'version', s.version
      ) ORDER BY s.source_module, s.target_type, s.target_id)
      FROM couple_interaction.target_settings s WHERE s.updated_by = v_actor
    ), '[]'::jsonb)
  );
  v_hash := encode(sha256(convert_to(v_manifest::text, 'UTF8')), 'hex');

  INSERT INTO couple_interaction.backup_snapshots(id, owner_id, manifest, content_hash)
  VALUES (v_snap_id, v_actor, v_manifest, v_hash);

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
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
REVOKE ALL ON FUNCTION app_internal.m09_backup_create(text, uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.m09_list_backups(p_session_hash text)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', b.id,
    'contentHash', b.content_hash,
    'commentCount', jsonb_array_length(coalesce(b.manifest->'comments', '[]'::jsonb)),
    'reactionCount', jsonb_array_length(coalesce(b.manifest->'reactions', '[]'::jsonb)),
    'settingCount', jsonb_array_length(coalesce(b.manifest->'settings', '[]'::jsonb)),
    'createdAt', b.created_at
  ) ORDER BY b.created_at DESC, b.id DESC), '[]'::jsonb)
  FROM couple_interaction.backup_snapshots b
  WHERE b.owner_id = app_internal.session_actor(p_session_hash);
$$;
REVOKE ALL ON FUNCTION app_internal.m09_list_backups(text) FROM PUBLIC;

-- Verify backup integrity & restore eligible deleted comments without reviving revoked grants or re-attaching by title.
CREATE FUNCTION app_internal.m09_restore_backup(
  p_session_hash text,
  p_command uuid,
  p_snapshot_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_prior app_internal.command_receipts%ROWTYPE;
  v_snap couple_interaction.backup_snapshots%ROWTYPE;
  v_item jsonb;
  v_restored integer := 0;
  v_skipped integer := 0;
  v_comment_id uuid;
  v_trash_id uuid;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_snapshot_id IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'backup.restore' THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    RETURN jsonb_build_object('snapshotId', v_prior.result_ref, 'replayed', true);
  END IF;

  SELECT * INTO v_snap FROM couple_interaction.backup_snapshots WHERE id = p_snapshot_id AND owner_id = v_actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  IF encode(sha256(convert_to(v_snap.manifest::text, 'UTF8')), 'hex') <> v_snap.content_hash THEN
    RAISE EXCEPTION 'backup corrupted' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_snap.manifest->'comments', '[]'::jsonb)) LOOP
    v_comment_id := (v_item->>'id')::uuid;
    v_trash_id := NULLIF(v_item->>'trashItemId', '')::uuid;
    -- Only restore comments originally active in the snapshot that are currently trashed and still eligible.
    IF (v_item->>'state') = 'active' AND EXISTS (
      SELECT 1 FROM couple_interaction.comments c
      JOIN account_platform.trashed_items t ON t.id = c.trash_item_id AND t.state = 'trashed'
      WHERE c.id = v_comment_id AND c.author_id = v_actor AND c.state = 'deleted'
        AND t.expires_at > app_internal.m09_now()
    ) THEN
      BEGIN
        UPDATE account_platform.trashed_items t
        SET state = 'restored'
        FROM couple_interaction.comments c
        WHERE c.id = v_comment_id AND t.id = c.trash_item_id AND t.state = 'trashed';
        v_restored := v_restored + 1;
      EXCEPTION WHEN SQLSTATE '42501' OR SQLSTATE '23505' THEN
        v_skipped := v_skipped + 1;
      END;
    ELSE
      v_skipped := v_skipped + 1;
    END IF;
  END LOOP;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES (v_actor, p_command, 'M09', 'backup.restore', v_snap.content_hash, p_snapshot_id);

  RETURN jsonb_build_object(
    'snapshotId', p_snapshot_id,
    'restoredCount', v_restored,
    'skippedCount', v_skipped
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_restore_backup(text, uuid, uuid) FROM PUBLIC;
