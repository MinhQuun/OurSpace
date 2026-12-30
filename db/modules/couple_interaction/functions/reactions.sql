-- Couple Interaction / Reactions

CREATE FUNCTION app_internal.m09_guard_reaction_types()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    RAISE EXCEPTION 'reaction_types is immutable' USING ERRCODE = '23514';
END;
$$;

CREATE FUNCTION app_internal.m09_list_reactions(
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
    v_counts JSONB;
    v_total BIGINT;
    v_my TEXT;
    v_actors JSONB;
BEGIN
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type,
        p_target_id);
    IF NOT v_res.allowed_view THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    SELECT COALESCE(jsonb_object_agg(rt.id, COALESCE(c.cnt, 0)), '{}'::JSONB),
        COALESCE(sum(COALESCE(c.cnt, 0)), 0)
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

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'actorId', r.actor_id,
        'reactionType', r.reaction_type,
        'updatedAt', r.updated_at,
        'isSelf', r.actor_id = v_actor
    ) ORDER BY r.updated_at DESC, r.id DESC), '[]'::JSONB)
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

CREATE FUNCTION app_internal.m09_set_reaction(
    p_session_hash TEXT,
    p_command UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_reaction_type TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM app_internal.m09_lock_target_space(p_session_hash, p_module, p_target_type, p_target_id);
    RETURN app_internal.m09_set_reaction_0408(p_session_hash, p_command, p_module, p_target_type,
        p_target_id, p_reaction_type);
END;
$$;

CREATE FUNCTION app_internal.m09_set_reaction_0408(
    p_session_hash TEXT,
    p_command UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_reaction_type TEXT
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
    v_curr couple_interaction.reactions%ROWTYPE;
    v_new_id UUID;
    v_now TIMESTAMPTZ;
    v_event_id UUID;
    v_event_type TEXT;
    v_final_type TEXT := NULL;
    v_action TEXT;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL OR p_module IS NULL OR p_target_type IS NULL
        OR p_target_id IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_reaction_type IS NOT NULL AND p_reaction_type NOT IN ('love', 'adore', 'haha', 'touched',
        'celebrate', 'special') THEN
        RAISE EXCEPTION 'invalid reaction type' USING ERRCODE = '22023';
    END IF;

    -- Serialize concurrent toggles from the same actor on the same target (QA-02).
    PERFORM pg_advisory_xact_lock(hashtextextended(
        'm09:react:' || p_module || ':' || p_target_type || ':' || p_target_id::TEXT || ':' ||
        v_actor::TEXT, 0
    ));

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_module, p_target_type, p_target_id, p_reaction_type
    )::TEXT, 'UTF8')), 'hex');

    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'reaction.set'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN app_internal.m09_list_reactions(p_session_hash, p_module, p_target_type, p_target_id);
    END IF;

    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type,
        p_target_id);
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
            SET is_active = FALSE, deactivated_at = v_now, updated_at = v_now, version = version + 1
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
            SET is_active = FALSE, deactivated_at = v_now, updated_at = v_now, version = version + 1
            WHERE id = v_curr.id;
        END IF;
        INSERT INTO couple_interaction.reactions(
            source_module, target_type, target_id, actor_id, reaction_type, is_active, version,
            created_at, updated_at
        ) VALUES (
            p_module, p_target_type, p_target_id, v_actor, p_reaction_type, TRUE, COALESCE(v_curr.version,
            0) + 1, v_now, v_now
        ) RETURNING id INTO v_new_id;
        v_event_type := 'reaction.set';
        v_action := CASE WHEN v_curr.id IS NULL THEN 'reaction.add'
            ELSE 'reaction.replace' END;
        v_final_type := p_reaction_type;
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M09', 'reaction.set', v_fingerprint, v_new_id);

    IF v_event_type IS NOT NULL THEN
        INSERT INTO couple_interaction.activity_events(
            source_module, target_type, target_id, actor_id, event_type, reaction_id, reaction_type,
            occurred_at
        ) VALUES (
            p_module, p_target_type, p_target_id, v_actor, v_event_type,
            CASE WHEN v_new_id <> p_target_id THEN v_new_id ELSE NULL END, v_final_type, v_now
        ) RETURNING id INTO v_event_id;

        INSERT INTO app_internal.outbox(
            event_id, actor_id, command_id, source_module, source_id, source_revision, event_type
        ) VALUES (
            v_event_id, v_actor, p_command, 'M09', v_event_id, COALESCE(v_curr.version, 0) + 1,
            'm09.' || v_event_type
        );
    END IF;

    PERFORM app_internal.m09_audit(
        v_actor, p_command, p_module, p_target_type, p_target_id,
        CASE WHEN v_new_id <> p_target_id THEN v_new_id ELSE NULL END,
        v_action, COALESCE(v_curr.version, 0), COALESCE(v_curr.version, 0) + 1,
        jsonb_build_object('mode', v_res.mode, 'role', v_res.grant_role, 'reactionType',
        v_final_type), 'ok'
    );

    RETURN app_internal.m09_list_reactions(p_session_hash, p_module, p_target_type, p_target_id);
END;
$$;
