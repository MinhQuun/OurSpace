-- M09 Comments, 2-level Replies, Immutable Edit Revisions, Soft Delete (30-day Trash), and Mentions.
-- Enforces P0-M09-02, P0-M09-03, D05–D09, D23, BR-M09-11..30, UC-M09-03..08, EX-M09-06..16,22..24,40.

-- Helper: return ACL-filtered display name for an account (never leaks unshared profile fields).
CREATE FUNCTION app_internal.m09_display_name(p_viewer uuid, p_subject uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT CASE
    WHEN p_viewer = p_subject THEN 'Bạn'
    ELSE coalesce(
      (
        SELECT NULLIF(btrim(p.display_name), '')
        FROM account_platform.profiles p
        JOIN account_platform.profile_field_grants g
          ON g.profile_id = p_subject
         AND g.grantee_id = p_viewer
         AND g.field = 'display_name'
         AND g.revoked_at IS NULL
        JOIN account_platform.couple_spaces s
          ON s.id = g.space_id AND s.state = 'active'
        WHERE p.user_id = p_subject
        LIMIT 1
      ),
      'Người thương'
    )
  END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_display_name(uuid, uuid) FROM PUBLIC;

-- Serialize comment payload for API responses (never leaks deleted/purged body text).
CREATE FUNCTION app_internal.m09_comment_json(p_viewer uuid, p_comment couple_interaction.comments)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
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
    'body', CASE WHEN p_comment.state = 'active' THEN p_comment.body ELSE NULL END,
    'state', p_comment.state,
    'isTombstone', p_comment.state <> 'active',
    'tombstoneLabel', CASE WHEN p_comment.state <> 'active' THEN 'Bình luận đã được xóa' ELSE NULL END,
    'isEdited', CASE WHEN p_comment.state = 'active' THEN p_comment.is_edited ELSE false END,
    'version', p_comment.version,
    'createdAt', p_comment.created_at,
    'updatedAt', p_comment.updated_at,
    'deletedAt', p_comment.deleted_at,
    'replyToAuthorLabel', CASE
      WHEN p_comment.reply_to_comment_id IS NOT NULL THEN (
        SELECT app_internal.m09_display_name(p_viewer, pc.author_id)
        FROM couple_interaction.comments pc
        WHERE pc.id = p_comment.reply_to_comment_id
      )
      ELSE NULL
    END,
    'mentions', CASE
      WHEN p_comment.state = 'active' THEN coalesce((
        SELECT jsonb_agg(m.mentioned_account_id ORDER BY m.created_at)
        FROM couple_interaction.comment_mentions m
        WHERE m.comment_id = p_comment.id
      ), '[]'::jsonb)
      ELSE '[]'::jsonb
    END
  );
$$;
REVOKE ALL ON FUNCTION app_internal.m09_comment_json(uuid, couple_interaction.comments) FROM PUBLIC;

-- CI-07: Mention candidates (returns active partner ONLY if BOTH caller and partner can view target).
CREATE FUNCTION app_internal.m09_mention_candidates(
  p_session_hash text,
  p_module text,
  p_target_type text,
  p_target_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_res record;
  v_partner uuid;
  v_partner_res record;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type, p_target_id);
  IF NOT v_res.allowed_view OR NOT v_res.can_comment THEN
    RETURN '[]'::jsonb;
  END IF;
  v_partner := app_internal.m09_active_partner(v_actor);
  IF v_partner IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;
  SELECT * INTO v_partner_res
  FROM app_internal.m09_resolve_target_for_account(v_partner, NULL, p_module, p_target_type, p_target_id);
  IF NOT v_partner_res.allowed_view THEN
    RETURN '[]'::jsonb;
  END IF;
  RETURN jsonb_build_array(jsonb_build_object(
    'accountId', v_partner,
    'displayName', app_internal.m09_display_name(v_actor, v_partner)
  ));
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_mention_candidates(text, text, text, uuid) FROM PUBLIC;

-- Create a root comment or 2-level reply (D05, D06, D09, D23).
CREATE FUNCTION app_internal.m09_create_comment(
  p_session_hash text,
  p_command uuid,
  p_module text,
  p_target_type text,
  p_target_id uuid,
  p_body text,
  p_reply_to_comment_id uuid,
  p_mentioned_account_ids uuid[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_res record;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_body text;
  v_now timestamptz;
  v_id uuid := gen_random_uuid();
  v_root_id uuid;
  v_reply_to uuid := NULL;
  v_parent couple_interaction.comments%ROWTYPE;
  v_comment couple_interaction.comments%ROWTYPE;
  v_event_id uuid;
  v_partner uuid;
  v_partner_res record;
  v_mention_id uuid;
  v_mention_event_id uuid;
  v_event_type text;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_module IS NULL OR p_target_type IS NULL OR p_target_id IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  IF p_body IS NULL THEN
    RAISE EXCEPTION 'blank comment' USING ERRCODE = '22023';
  END IF;
  v_body := replace(replace(p_body, E'\r\n', E'\n'), E'\r', E'\n');
  IF length(v_body) > 10000 OR v_body !~ '[^[:space:]]' THEN
    RAISE EXCEPTION 'invalid comment body' USING ERRCODE = '22023';
  END IF;

  -- Serialize idempotent retries per (actor, command).
  PERFORM pg_advisory_xact_lock(hashtextextended('m09:cmd:' || v_actor::text || ':' || p_command::text, 0));

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_module, p_target_type, p_target_id, v_body, p_reply_to_comment_id, coalesce(p_mentioned_account_ids, '{}'::uuid[])
  )::text, 'UTF8')), 'hex');

  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'comment.create' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type, p_target_id);
    IF NOT v_res.allowed_view THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = v_prior.result_ref;
    RETURN app_internal.m09_comment_json(v_actor, v_comment);
  END IF;

  -- Re-check source ACL + lifecycle + mode right before insert (BR-M09-12).
  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type, p_target_id);
  IF NOT v_res.allowed_view OR NOT v_res.can_comment THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  -- Validate parent/root for replies (strictly 2 display levels, no cross-target reply).
  IF p_reply_to_comment_id IS NOT NULL THEN
    SELECT * INTO v_parent FROM couple_interaction.comments WHERE id = p_reply_to_comment_id;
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

  INSERT INTO couple_interaction.comments(
    id, source_module, target_type, target_id, root_id, reply_to_comment_id,
    author_id, body, state, is_edited, version, created_at, updated_at
  ) VALUES (
    v_id, p_module, p_target_type, p_target_id, v_root_id, v_reply_to,
    v_actor, v_body, 'active', false, 1, v_now, v_now
  ) RETURNING * INTO v_comment;

  INSERT INTO couple_interaction.comment_revisions(comment_id, revision, author_id, body, created_at)
  VALUES (v_id, 1, v_actor, v_body, v_now);

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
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
        FROM app_internal.m09_resolve_target_for_account(v_partner, NULL, p_module, p_target_type, p_target_id);
        IF v_partner_res.allowed_view THEN
          INSERT INTO couple_interaction.comment_mentions(comment_id, comment_version, mentioned_account_id, created_at)
          VALUES (v_id, 1, v_partner, v_now)
          ON CONFLICT (comment_id, mentioned_account_id) DO NOTHING;

          v_mention_event_id := gen_random_uuid();
          INSERT INTO app_internal.outbox(
            event_id, actor_id, command_id, source_module, source_id, source_revision, event_type
          ) VALUES (
            v_mention_event_id, v_actor, p_command, 'M09', v_id, 1, 'm09.mention.created'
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
REVOKE ALL ON FUNCTION app_internal.m09_create_comment(text, uuid, text, text, uuid, text, uuid, uuid[]) FROM PUBLIC;

-- Edit own comment with expected_version concurrency guard (no resurrection after delete, no duplicate comment notice).
CREATE FUNCTION app_internal.m09_edit_comment(
  p_session_hash text,
  p_command uuid,
  p_comment_id uuid,
  p_expected_version bigint,
  p_new_body text,
  p_mentioned_account_ids uuid[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_body text;
  v_comment couple_interaction.comments%ROWTYPE;
  v_res record;
  v_now timestamptz;
  v_new_ver bigint;
  v_partner uuid;
  v_partner_res record;
  v_mention_id uuid;
  v_inserted_mention uuid;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_comment_id IS NULL OR p_expected_version IS NULL OR p_expected_version < 1 THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  IF p_new_body IS NULL THEN
    RAISE EXCEPTION 'blank comment' USING ERRCODE = '22023';
  END IF;
  v_body := replace(replace(p_new_body, E'\r\n', E'\n'), E'\r', E'\n');
  IF length(v_body) > 10000 OR v_body !~ '[^[:space:]]' THEN
    RAISE EXCEPTION 'invalid comment body' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('m09:cmd:' || v_actor::text || ':' || p_command::text, 0));

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_comment_id, p_expected_version, v_body, coalesce(p_mentioned_account_ids, '{}'::uuid[])
  )::text, 'UTF8')), 'hex');

  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'comment.edit' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = p_comment_id;
    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
    IF NOT v_res.allowed_view THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    RETURN app_internal.m09_comment_json(v_actor, v_comment);
  END IF;

  SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = p_comment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  -- Author-only edit (source editor CANNOT edit partner's comment!).
  IF v_comment.author_id <> v_actor THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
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
  SET body = v_body, is_edited = true, version = v_new_ver, updated_at = v_now
  WHERE id = p_comment_id
  RETURNING * INTO v_comment;

  INSERT INTO couple_interaction.comment_revisions(comment_id, revision, author_id, body, created_at)
  VALUES (p_comment_id, v_new_ver, v_actor, v_body, v_now);

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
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
        FROM app_internal.m09_resolve_target_for_account(v_partner, NULL, v_comment.source_module, v_comment.target_type, v_comment.target_id);
        IF v_partner_res.allowed_view THEN
          INSERT INTO couple_interaction.comment_mentions(comment_id, comment_version, mentioned_account_id, created_at)
          VALUES (p_comment_id, v_new_ver, v_partner, v_now)
          ON CONFLICT (comment_id, mentioned_account_id) DO NOTHING
          RETURNING id INTO v_inserted_mention;

          IF v_inserted_mention IS NOT NULL THEN
            INSERT INTO app_internal.outbox(
              event_id, actor_id, command_id, source_module, source_id, source_revision, event_type
            ) VALUES (
              gen_random_uuid(), v_actor, p_command, 'M09', p_comment_id, v_new_ver, 'm09.mention.created'
            );
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO couple_interaction.activity_events(
    source_module, target_type, target_id, actor_id, event_type, comment_id, occurred_at
  ) VALUES (
    v_comment.source_module, v_comment.target_type, v_comment.target_id, v_actor, 'comment.edited', p_comment_id, v_now
  );

  PERFORM app_internal.m09_audit(
    v_actor, p_command, v_comment.source_module, v_comment.target_type, v_comment.target_id, p_comment_id,
    'comment.edited', p_expected_version, v_new_ver,
    jsonb_build_object('mode', v_res.mode, 'role', v_res.grant_role), 'ok'
  );

  RETURN app_internal.m09_comment_json(v_actor, v_comment);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_edit_comment(text, uuid, uuid, bigint, text, uuid[]) FROM PUBLIC;

-- Soft delete own comment into 30-day Trash Center (neutral tombstone preserves valid replies).
CREATE FUNCTION app_internal.m09_delete_comment(
  p_session_hash text,
  p_command uuid,
  p_comment_id uuid,
  p_expected_version bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_comment couple_interaction.comments%ROWTYPE;
  v_res record;
  v_now timestamptz;
  v_new_ver bigint;
  v_trash_id uuid := gen_random_uuid();
  v_space uuid;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_comment_id IS NULL OR p_expected_version IS NULL OR p_expected_version < 1 THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('m09:cmd:' || v_actor::text || ':' || p_command::text, 0));

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(p_comment_id, p_expected_version)::text, 'UTF8')), 'hex');

  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'comment.delete' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = p_comment_id;
    RETURN app_internal.m09_comment_json(v_actor, v_comment);
  END IF;

  SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = p_comment_id FOR UPDATE;
  IF NOT FOUND OR v_comment.author_id <> v_actor THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  -- Idempotent retry on already-deleted comment doesn't resurrect or error if deleted by author.
  IF v_comment.state = 'deleted' THEN
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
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

  -- Neutral title_key: NEVER store deleted comment body in Trash Center!
  INSERT INTO account_platform.trashed_items(
    id, owner_id, space_id, source_module, source_type, source_id, title_key, trashed_at, expires_at, state
  ) VALUES (
    v_trash_id, v_actor, v_space, 'M09', 'comment', p_comment_id, 'Bình luận đã xóa',
    v_now, v_now + interval '30 days', 'trashed'
  );

  UPDATE couple_interaction.comments
  SET state = 'deleted', deleted_at = v_now, deleted_by = v_actor, updated_at = v_now,
      version = v_new_ver, trash_item_id = v_trash_id
  WHERE id = p_comment_id
  RETURNING * INTO v_comment;

  INSERT INTO couple_interaction.activity_events(
    source_module, target_type, target_id, actor_id, event_type, comment_id, occurred_at
  ) VALUES (
    v_comment.source_module, v_comment.target_type, v_comment.target_id, v_actor, 'comment.deleted', p_comment_id, v_now
  );

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES (v_actor, p_command, 'M09', 'comment.delete', v_fingerprint, p_comment_id);

  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
  PERFORM app_internal.m09_audit(
    v_actor, p_command, v_comment.source_module, v_comment.target_type, v_comment.target_id, p_comment_id,
    'comment.deleted', p_expected_version, v_new_ver,
    jsonb_build_object('mode', coalesce(v_res.mode, 'unavailable'), 'trashItemId', v_trash_id), 'ok'
  );

  RETURN app_internal.m09_comment_json(v_actor, v_comment);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_delete_comment(text, uuid, uuid, bigint) FROM PUBLIC;

-- List paginated 2-level comment threads for an authorized target.
CREATE FUNCTION app_internal.m09_list_comments(
  p_session_hash text,
  p_module text,
  p_target_type text,
  p_target_id uuid,
  p_cursor_created_at timestamptz DEFAULT NULL,
  p_cursor_id uuid DEFAULT NULL,
  p_limit integer DEFAULT 20
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_res record;
  v_lim integer := GREATEST(1, LEAST(coalesce(p_limit, 20), 100));
  v_roots couple_interaction.comments[];
  v_has_more boolean := false;
  v_items jsonb := '[]'::jsonb;
  v_root couple_interaction.comments;
  v_replies jsonb;
  v_next_cursor jsonb := NULL;
  v_idx integer;
  v_take integer;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type, p_target_id);
  IF NOT v_res.allowed_view THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  SELECT array_agg(c ORDER BY c.created_at ASC, c.id ASC) INTO v_roots
  FROM (
    SELECT * FROM couple_interaction.comments c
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
    RETURN jsonb_build_object('comments', '[]'::jsonb, 'nextCursor', NULL);
  END IF;

  IF array_length(v_roots, 1) > v_lim THEN
    v_has_more := true;
    v_take := v_lim;
  ELSE
    v_take := array_length(v_roots, 1);
  END IF;

  FOR v_idx IN 1..v_take LOOP
    v_root := v_roots[v_idx];
    SELECT coalesce(jsonb_agg(app_internal.m09_comment_json(v_actor, r) ORDER BY r.created_at ASC, r.id ASC), '[]'::jsonb)
    INTO v_replies
    FROM couple_interaction.comments r
    WHERE r.root_id = v_root.id AND r.id <> v_root.id;

    v_items := v_items || jsonb_build_array(
      app_internal.m09_comment_json(v_actor, v_root) || jsonb_build_object('replies', v_replies)
    );
  END LOOP;

  IF v_has_more THEN
    v_root := v_roots[v_take];
    v_next_cursor := jsonb_build_object('createdAt', v_root.created_at, 'id', v_root.id);
  END IF;

  RETURN jsonb_build_object('comments', v_items, 'nextCursor', v_next_cursor);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_list_comments(text, text, text, uuid, timestamptz, uuid, integer) FROM PUBLIC;
