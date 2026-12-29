-- M09 Reactions (P0-M09-01, D03, D04, D23, BR-M09-01..10, AC-M09-01..10).
-- Exact 6 reaction types, at most 1 active reaction per (actor, target).
-- Deterministic serialization on (target, actor) for concurrent devices, idempotent command receipts.

CREATE FUNCTION app_internal.m09_list_reactions(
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
  v_counts jsonb;
  v_total bigint;
  v_my text;
  v_actors jsonb;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type, p_target_id);
  IF NOT v_res.allowed_view THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  SELECT coalesce(jsonb_object_agg(rt.id, coalesce(c.cnt, 0)), '{}'::jsonb),
         coalesce(sum(coalesce(c.cnt, 0)), 0)
  INTO v_counts, v_total
  FROM couple_interaction.reaction_types rt
  LEFT JOIN (
    SELECT r.reaction_type, count(*) AS cnt
    FROM couple_interaction.reactions r
    WHERE r.source_module = p_module AND r.target_type = p_target_type
      AND r.target_id = p_target_id AND r.is_active
    GROUP BY r.reaction_type
  ) c ON c.reaction_type = rt.id;

  SELECT r.reaction_type INTO v_my
  FROM couple_interaction.reactions r
  WHERE r.source_module = p_module AND r.target_type = p_target_type
    AND r.target_id = p_target_id AND r.actor_id = v_actor AND r.is_active;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'actorId', r.actor_id,
    'reactionType', r.reaction_type,
    'updatedAt', r.updated_at,
    'isSelf', r.actor_id = v_actor
  ) ORDER BY r.updated_at DESC, r.id DESC), '[]'::jsonb)
  INTO v_actors
  FROM couple_interaction.reactions r
  WHERE r.source_module = p_module AND r.target_type = p_target_type
    AND r.target_id = p_target_id AND r.is_active;

  RETURN jsonb_build_object(
    'counts', v_counts,
    'total', v_total,
    'myReaction', v_my,
    'actors', v_actors
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_list_reactions(text, text, text, uuid) FROM PUBLIC;

-- Set/replace/remove a reaction. Passing NULL or the same active reaction_type removes it.
CREATE FUNCTION app_internal.m09_set_reaction(
  p_session_hash text,
  p_command uuid,
  p_module text,
  p_target_type text,
  p_target_id uuid,
  p_reaction_type text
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
  v_curr couple_interaction.reactions%ROWTYPE;
  v_new_id uuid;
  v_now timestamptz;
  v_event_id uuid;
  v_event_type text;
  v_final_type text := NULL;
  v_action text;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_module IS NULL OR p_target_type IS NULL OR p_target_id IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  IF p_reaction_type IS NOT NULL AND p_reaction_type NOT IN ('love','adore','haha','touched','celebrate','special') THEN
    RAISE EXCEPTION 'invalid reaction type' USING ERRCODE = '22023';
  END IF;

  -- Serialize concurrent toggles from the same actor on the same target (QA-02).
  PERFORM pg_advisory_xact_lock(hashtextextended(
    'm09:react:' || p_module || ':' || p_target_type || ':' || p_target_id::text || ':' || v_actor::text, 0
  ));

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_module, p_target_type, p_target_id, p_reaction_type
  )::text, 'UTF8')), 'hex');

  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'reaction.set' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    RETURN app_internal.m09_list_reactions(p_session_hash, p_module, p_target_type, p_target_id);
  END IF;

  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type, p_target_id);
  IF NOT v_res.allowed_view OR NOT v_res.can_react THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  v_now := app_internal.m09_now();

  SELECT * INTO v_curr FROM couple_interaction.reactions r
  WHERE r.source_module = p_module AND r.target_type = p_target_type
    AND r.target_id = p_target_id AND r.actor_id = v_actor AND r.is_active
  FOR UPDATE;

  IF p_reaction_type IS NULL OR (FOUND AND v_curr.reaction_type = p_reaction_type) THEN
    -- Remove active reaction (idempotent if already absent).
    IF FOUND THEN
      UPDATE couple_interaction.reactions
      SET is_active = false, deactivated_at = v_now, updated_at = v_now, version = version + 1
      WHERE id = v_curr.id;
      v_new_id := v_curr.id;
      v_event_type := 'reaction.removed';
      v_action := 'reaction.remove';
    ELSE
      v_new_id := p_target_id;
      v_event_type := NULL;
      v_action := 'reaction.remove.noop';
    END IF;
    v_final_type := NULL;
  ELSE
    -- Deactivate previous active reaction (if any), then insert new active reaction.
    IF FOUND THEN
      UPDATE couple_interaction.reactions
      SET is_active = false, deactivated_at = v_now, updated_at = v_now, version = version + 1
      WHERE id = v_curr.id;
    END IF;
    INSERT INTO couple_interaction.reactions(
      source_module, target_type, target_id, actor_id, reaction_type, is_active, version, created_at, updated_at
    ) VALUES (
      p_module, p_target_type, p_target_id, v_actor, p_reaction_type, true, coalesce(v_curr.version, 0) + 1, v_now, v_now
    ) RETURNING id INTO v_new_id;
    v_event_type := 'reaction.set';
    v_action := CASE WHEN v_curr.id IS NULL THEN 'reaction.add' ELSE 'reaction.replace' END;
    v_final_type := p_reaction_type;
  END IF;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES (v_actor, p_command, 'M09', 'reaction.set', v_fingerprint, v_new_id);

  IF v_event_type IS NOT NULL THEN
    INSERT INTO couple_interaction.activity_events(
      source_module, target_type, target_id, actor_id, event_type, reaction_id, reaction_type, occurred_at
    ) VALUES (
      p_module, p_target_type, p_target_id, v_actor, v_event_type,
      CASE WHEN v_new_id <> p_target_id THEN v_new_id ELSE NULL END, v_final_type, v_now
    ) RETURNING id INTO v_event_id;

    INSERT INTO app_internal.outbox(
      event_id, actor_id, command_id, source_module, source_id, source_revision, event_type
    ) VALUES (
      v_event_id, v_actor, p_command, 'M09', v_event_id, coalesce(v_curr.version, 0) + 1,
      'm09.' || v_event_type
    );
  END IF;

  PERFORM app_internal.m09_audit(
    v_actor, p_command, p_module, p_target_type, p_target_id,
    CASE WHEN v_new_id <> p_target_id THEN v_new_id ELSE NULL END,
    v_action, coalesce(v_curr.version, 0), coalesce(v_curr.version, 0) + 1,
    jsonb_build_object('mode', v_res.mode, 'role', v_res.grant_role, 'reactionType', v_final_type), 'ok'
  );

  RETURN app_internal.m09_list_reactions(p_session_hash, p_module, p_target_type, p_target_id);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_set_reaction(text, uuid, text, text, uuid, text) FROM PUBLIC;
