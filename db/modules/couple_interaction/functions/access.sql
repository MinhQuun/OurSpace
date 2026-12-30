-- Couple Interaction / Access

CREATE FUNCTION app_internal.m09_account_can_read_resource(p_actor UUID, p_resource UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM account_platform.resources r
        WHERE r.id = p_resource
        AND p_actor IS NOT NULL
        AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND (r.module <> 'M07' OR NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants mg
        WHERE mg.resource_id = r.id AND mg.revoked_at IS NULL
        AND NOT budget_savings.reconciliation_open(
        mg.space_id,
        CASE WHEN r.kind = 'expense' THEN (
        SELECT e.confirmed_at FROM budget_savings.expenses e
        WHERE e.id = r.id AND e.status = 'confirmed'
    ) ELSE '-infinity'::TIMESTAMPTZ END
    )
    ))
        AND (
        r.owner_id = p_actor
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE g.resource_id = r.id
        AND g.grantee_id = p_actor
        AND g.revoked_at IS NULL
        AND g.role IN ('viewer', 'commenter', 'editor')
        AND (
        s.state = 'active'
        OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > statement_timestamp())
    )
    )
    )
    );
$$;

CREATE FUNCTION app_internal.m09_active_partner(p_actor UUID)
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m2.account_id
    FROM account_platform.couple_memberships m1
    JOIN account_platform.couple_spaces s ON s.id = m1.space_id AND s.state = 'active'
    JOIN account_platform.couple_memberships m2 ON m2.space_id = m1.space_id
        AND m2.account_id <> m1.account_id
    JOIN account_platform.accounts a ON a.id = m2.account_id AND a.state = 'active'
    WHERE m1.account_id = p_actor
    LIMIT 1;
$$;

CREATE FUNCTION app_internal.m09_actor_active_in_resource_space(p_actor UUID, p_owner UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE
    WHEN p_actor = p_owner THEN TRUE
    ELSE EXISTS (
        SELECT 1 FROM account_platform.couple_memberships m1
        JOIN account_platform.couple_spaces s ON s.id = m1.space_id
        AND s.state = 'active'
        JOIN account_platform.couple_memberships m2 ON m2.space_id = m1.space_id
        AND m2.account_id = p_owner
        JOIN account_platform.accounts a1 ON a1.id = p_actor AND a1.state = 'active'
        JOIN account_platform.accounts a2 ON a2.id = p_owner AND a2.state = 'active'
        WHERE m1.account_id = p_actor
    )
    END;
$$;

CREATE FUNCTION app_internal.m09_audit(
    p_actor UUID,
    p_command UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_entity_id UUID,
    p_action TEXT,
    p_prev_ver BIGINT,
    p_curr_ver BIGINT,
    p_perm_snapshot JSONB,
    p_result TEXT
)
RETURNS void
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    INSERT INTO couple_interaction.audit_events(
        actor_id, command_id, source_module, target_type, target_id,
        entity_id, action, previous_version, current_version, permission_snapshot, result,
        occurred_at
    ) VALUES (
        p_actor, p_command, p_module, p_target_type, p_target_id,
        p_entity_id, p_action, p_prev_ver, p_curr_ver, COALESCE(p_perm_snapshot, '{}'::JSONB),
        p_result, app_internal.m09_now()
    );
$$;

CREATE FUNCTION app_internal.m09_display_name(p_viewer UUID, p_subject UUID)
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE
    WHEN p_viewer = p_subject THEN 'Bạn'
    ELSE COALESCE(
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

CREATE FUNCTION app_internal.m09_guard_append_only()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_TABLE_NAME = 'comment_revisions' AND TG_OP = 'UPDATE'
        AND current_setting('app.m09_purge_scrub', TRUE) = '1'
        AND NEW.id = OLD.id
        AND NEW.comment_id = OLD.comment_id
        AND NEW.revision = OLD.revision
        AND NEW.author_id = OLD.author_id
        AND NEW.body = '' THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'append-only table' USING ERRCODE = '23514';
END;
$$;

CREATE FUNCTION app_internal.m09_lock_target_space(
    p_session_hash TEXT,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_res record;
BEGIN
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target_for_account_0413(
        v_actor, p_session_hash, p_module, p_target_type, p_target_id
    );
    IF v_res.owner_id IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF NOT app_internal.m09_resource_space_active(
        v_actor, v_res.owner_id, p_module, p_target_type, p_target_id, TRUE
    ) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
END;
$$;

CREATE FUNCTION app_internal.m09_m08_capsule_visible_for_account(
    p_actor UUID,
    p_capsule_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_cap special_moments.time_capsules%ROWTYPE;
    v_space UUID;
    v_rec special_moments.time_capsule_recipients%ROWTYPE;
    v_snap special_moments.time_capsule_snapshots%ROWTYPE;
    v_media JSONB;
    v_item JSONB;
    v_raw_id TEXT;
    v_media_id UUID;
BEGIN
    IF p_actor IS NULL OR p_capsule_id IS NULL THEN
        RETURN FALSE;
    END IF;
    SELECT * INTO v_cap FROM special_moments.time_capsules c
    JOIN account_platform.resources r ON r.id = c.id AND r.module = 'M08'
        AND r.kind = 'time_capsule' AND r.deleted_at IS NULL
    WHERE c.id = p_capsule_id;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF v_cap.state <> 'sealed' OR v_cap.cancelled_at IS NOT NULL OR v_cap.revoked_at IS NOT NULL
        THEN
        RETURN FALSE;
    END IF;
    IF app_internal.m08_now() < v_cap.unlock_at THEN
        RETURN FALSE;
    END IF;
    -- Live active space and consent check (D35), plus active membership check for p_actor (REV-0099).
    v_space := app_internal.m08_capsule_space(p_capsule_id);
    IF v_space IS NULL OR NOT EXISTS (
        SELECT 1 FROM account_platform.couple_memberships m
        WHERE m.space_id = v_space AND m.account_id = p_actor
    ) THEN
        RETURN FALSE;
    END IF;
    -- Recipient must have individually OPENED this capsule (DEC-02.A4).
    SELECT * INTO v_rec FROM special_moments.time_capsule_recipients tr
    WHERE tr.capsule_id = p_capsule_id AND tr.recipient_id = p_actor
        AND tr.opened_at IS NOT NULL;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    -- Every pinned media asset in snapshot must still be readable by p_actor.
    IF v_cap.content IS NULL THEN
        SELECT * INTO v_snap FROM special_moments.time_capsule_snapshots s
            WHERE s.capsule_id = p_capsule_id;
        IF NOT FOUND THEN
            RETURN FALSE;
        END IF;
        v_media := v_snap.snapshot->'media';
        IF jsonb_typeof(v_media) <> 'array' THEN
            RETURN FALSE;
        END IF;
        FOR v_item IN SELECT value FROM jsonb_array_elements(v_media) LOOP
            v_raw_id := COALESCE(NULLIF(v_item->>'media_id', ''), NULLIF(v_item->>'id', ''));
            IF v_raw_id IS NULL OR v_raw_id !~*
                '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
                RETURN FALSE;
            END IF;
            v_media_id := v_raw_id::UUID;
            IF NOT app_internal.m09_account_can_read_resource(p_actor, v_media_id) THEN
                RETURN FALSE;
            END IF;
        END LOOP;
    END IF;
    RETURN TRUE;
END;
$_$;

CREATE FUNCTION app_internal.m09_read_history(
    p_session_hash TEXT,
    p_module TEXT DEFAULT NULL::TEXT,
    p_target_type TEXT DEFAULT NULL::TEXT,
    p_target_id UUID DEFAULT NULL::UUID,
    p_comment_id UUID DEFAULT NULL::UUID
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_ev couple_interaction.audit_events%ROWTYPE;
    v_res record;
    v_events JSONB := '[]'::JSONB;
    v_revisions JSONB := '[]'::JSONB;
    v_comment couple_interaction.comments
    %ROWTYPE;
    v_emitted INTEGER := 0;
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
    LOOP
        SELECT * INTO v_res
        FROM app_internal.m09_resolve_target(p_session_hash, v_ev.source_module, v_ev.target_type,
            v_ev.target_id);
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
        v_emitted := v_emitted + 1;
        EXIT WHEN v_emitted >= 100;
    END LOOP;

    IF p_comment_id IS NOT NULL THEN
        SELECT * INTO v_comment FROM couple_interaction.comments
        WHERE id = p_comment_id;
        IF FOUND AND v_comment.author_id = v_actor AND v_comment.state = 'active' THEN
            SELECT * INTO v_res
            FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type,
                v_comment.target_id);
            IF v_res.allowed_view THEN
                SELECT COALESCE(jsonb_agg(jsonb_build_object(
                    'revision', r.revision,
                    'body', r.body,
                    'createdAt', r.created_at
                ) ORDER BY r.revision DESC), '[]'::JSONB)
                INTO v_revisions
                FROM couple_interaction.comment_revisions r
                WHERE r.comment_id = p_comment_id;
            END IF;
        END IF;
    END IF;

    RETURN jsonb_build_object('events', v_events, 'revisions', v_revisions);
END;
$$;

CREATE FUNCTION app_internal.m09_read_target_policy(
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
    v_partner_cap JSONB := NULL;
    v_partner_res record;
BEGIN
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type,
        p_target_id);
    IF NOT v_res.allowed_view THEN
        RETURN jsonb_build_object('allowedView', FALSE);
    END IF;

    IF v_res.can_manage_settings THEN
        v_partner := app_internal.m09_active_partner(v_actor);
        IF v_partner IS NOT NULL THEN
            SELECT * INTO v_partner_res
            FROM app_internal.m09_resolve_target_for_account(v_partner, NULL, p_module,
                p_target_type, p_target_id);
            IF v_partner_res.allowed_view THEN
                SELECT jsonb_build_object(
                    'granteeId', v_partner,
                    'canReact', v_partner_res.source_can_react,
                    'canComment', v_partner_res.source_can_comment,
                    'grantRole', v_partner_res.grant_role,
                    'hasExplicitCapability', v_partner_res.has_explicit_capability,
                    'version', COALESCE((
                    SELECT sc.version FROM couple_interaction.source_capabilities sc
                    WHERE sc.source_module = p_module AND sc.target_type = p_target_type
                    AND sc.target_id = p_target_id AND sc.grantee_id = v_partner
                ), 0)
                ) INTO v_partner_cap;
            END IF;
        END IF;
    END IF;

    RETURN jsonb_build_object(
        'allowedView', TRUE,
        'viewerAccountId', v_actor,
        'sourceModule', p_module,
        'targetType', p_target_type,
        'targetId', p_target_id,
        'safeLabel', v_res.safe_label,
        'targetState', v_res.target_state,
        'linkHref', v_res.link_href,
        'mode', v_res.mode,
        'modeVersion', v_res.mode_version,
        'sourceCanReact', v_res.source_can_react,
        'sourceCanComment', v_res.source_can_comment,
        'canReact', v_res.can_react,
        'canComment', v_res.can_comment,
        'canManageSettings', v_res.can_manage_settings,
        'grantRole', v_res.grant_role,
        'hasExplicitCapability', v_res.has_explicit_capability,
        'spaceActive', v_res.space_active,
        'partnerCapability', v_partner_cap
    );
END;
$$;

CREATE FUNCTION app_internal.m09_resolve_target_for_account(
    p_actor UUID,
    p_session_hash TEXT,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID
)
RETURNS TABLE(
    allowed_view BOOLEAN,
    source_can_react BOOLEAN,
    source_can_comment BOOLEAN,
    can_react BOOLEAN,
    can_comment BOOLEAN,
    can_manage_settings BOOLEAN,
    owner_id UUID,
    target_state TEXT,
    safe_label TEXT,
    link_href TEXT,
    mode TEXT,
    mode_version BIGINT,
    grant_role TEXT,
    has_explicit_capability BOOLEAN,
    space_active BOOLEAN
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_row record;
    v_active BOOLEAN;
BEGIN
    SELECT * INTO v_row
    FROM app_internal.m09_resolve_target_for_account_0413(
        p_actor, p_session_hash, p_module, p_target_type, p_target_id
    );
    IF NOT FOUND THEN
        RETURN QUERY SELECT
        FALSE, FALSE, FALSE, FALSE, FALSE, FALSE,
            NULL::UUID, NULL::TEXT, NULL::TEXT, NULL::TEXT,
            NULL::TEXT, NULL::BIGINT, NULL::TEXT, FALSE, FALSE;
        RETURN;
    END IF;
    IF NOT v_row.allowed_view THEN
        RETURN QUERY SELECT
        v_row.allowed_view, v_row.source_can_react, v_row.source_can_comment,
            v_row.can_react, v_row.can_comment, v_row.can_manage_settings,
            v_row.owner_id, v_row.target_state, v_row.safe_label, v_row.link_href,
            v_row.mode, v_row.mode_version, v_row.grant_role, v_row.has_explicit_capability,
            v_row.space_active;
        RETURN;
    END IF;

    v_active := app_internal.m09_resource_space_active(
        p_actor, v_row.owner_id, p_module, p_target_type, p_target_id, FALSE
    );
    RETURN QUERY SELECT
    v_row.allowed_view,
        (v_row.source_can_react AND v_active),
        (v_row.source_can_comment AND v_active),
        (v_row.can_react AND v_active),
        (v_row.can_comment AND v_active),
        (v_row.can_manage_settings AND v_active),
        v_row.owner_id, v_row.target_state, v_row.safe_label, v_row.link_href,
        v_row.mode, v_row.mode_version, v_row.grant_role, v_row.has_explicit_capability,
        v_active;
END;
$$;

CREATE FUNCTION app_internal.m09_resolve_target_for_account_0413(
    p_actor UUID,
    p_session_hash TEXT,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID
)
RETURNS TABLE(
    allowed_view BOOLEAN,
    source_can_react BOOLEAN,
    source_can_comment BOOLEAN,
    can_react BOOLEAN,
    can_comment BOOLEAN,
    can_manage_settings BOOLEAN,
    owner_id UUID,
    target_state TEXT,
    safe_label TEXT,
    link_href TEXT,
    mode TEXT,
    mode_version BIGINT,
    grant_role TEXT,
    has_explicit_capability BOOLEAN,
    space_active BOOLEAN
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_owner UUID := NULL;
    v_state TEXT := 'unavailable';
    v_label TEXT := NULL;
    v_href TEXT := NULL;
    v_role TEXT := NULL;
    v_allowed BOOLEAN := FALSE;
    v_space_active BOOLEAN := FALSE;
    v_src_react BOOLEAN := FALSE;
    v_src_comment BOOLEAN := FALSE;
    v_can_manage BOOLEAN := FALSE;
    v_cap couple_interaction.source_capabilities%ROWTYPE;
    v_has_cap BOOLEAN := FALSE;
    v_setting couple_interaction.target_settings%ROWTYPE;
    v_mode TEXT := 'both';
    v_mode_ver BIGINT := 0;
    v_acl_res_id UUID := NULL;
    v_book_id UUID := NULL;
    v_trip_id UUID := NULL;
    v_space_id UUID := NULL;
    v_m08_auto_interact BOOLEAN := FALSE;
    v_m08_rec_visible BOOLEAN := FALSE;
    v_acc_state TEXT;
BEGIN
    IF p_actor IS NULL OR p_module IS NULL OR p_target_type IS NULL
        OR p_target_id IS NULL THEN
        RETURN QUERY SELECT FALSE, FALSE, FALSE, FALSE, FALSE, FALSE, NULL::UUID, 'unavailable'::TEXT,
            NULL::TEXT, NULL::TEXT, 'read_only'::TEXT, 0::BIGINT, NULL::TEXT, FALSE, FALSE;
        RETURN;
    END IF;

    SELECT state INTO v_acc_state FROM account_platform.accounts WHERE id = p_actor;
    IF v_acc_state IS DISTINCT FROM 'active' THEN
        RETURN QUERY SELECT FALSE, FALSE, FALSE, FALSE, FALSE, FALSE, NULL::UUID, 'unavailable'::TEXT,
            NULL::TEXT, NULL::TEXT, 'read_only'::TEXT, 0::BIGINT, NULL::TEXT, FALSE, FALSE;
        RETURN;
    END IF;

    -- Resolve per allowlisted (source_module, target_type) with accurate M01-M08 deep links (REV-0092).
    IF p_module = 'M01' AND p_target_type = 'photobook' THEN
        SELECT b.owner_id, b.status, b.title INTO v_owner, v_state, v_label
        FROM photobooks.photobooks b
        JOIN account_platform.resources r ON r.id = b.id AND r.module = 'M01'
            AND r.kind = 'photobook' AND r.deleted_at IS NULL
        WHERE b.id = p_target_id AND b.status <> 'trashed';
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/photobooks/' || p_target_id::TEXT;
        END IF;

    ELSIF p_module = 'M01' AND p_target_type = 'page' THEN
        SELECT p.owner_id, b.status, p.book_id, COALESCE(NULLIF(btrim(p.title), ''),
            'Trang photobook')
        INTO v_owner, v_state, v_book_id, v_label
        FROM photobooks.pages p
        JOIN photobooks.photobooks b ON b.id = p.book_id
        JOIN account_platform.resources br ON br.id = b.id AND br.deleted_at IS NULL
        JOIN account_platform.resources pr ON pr.id = p.id AND pr.deleted_at IS NULL
        WHERE p.id = p_target_id AND b.status <> 'trashed';
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, v_book_id) THEN
            IF EXISTS (
                SELECT 1 FROM photobooks.pages p
                WHERE p.id = p_target_id
                AND (p.access_mode = 'inherited' OR app_internal.m09_account_can_read_resource(
                p_actor, p.id))
            ) THEN
                v_allowed := TRUE;
                v_acl_res_id := CASE WHEN EXISTS (
                    SELECT 1 FROM photobooks.pages p WHERE p.id = p_target_id
                    AND p.access_mode = 'inherited'
                ) THEN v_book_id ELSE p_target_id END;
                v_href := '/photobooks/' || v_book_id::TEXT || '#page=' || p_target_id::TEXT;
            END IF;
        END IF;

    ELSIF p_module = 'M01' AND p_target_type = 'diary' THEN
        SELECT d.owner_id, d.status, COALESCE(NULLIF(btrim(d.title), ''), 'Nhật ký ' || d.event_date::TEXT)
        INTO v_owner, v_state, v_label
        FROM photobooks.diary_entries d
        JOIN account_platform.resources r ON r.id = d.id AND r.module = 'M01'
            AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
        WHERE d.id = p_target_id AND d.status <> 'trashed';
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/diary/read?entry=' || p_target_id::TEXT;
        END IF;

    ELSIF p_module = 'M02' AND p_target_type = 'media' THEN
        SELECT r.owner_id, 'active', m.title INTO v_owner, v_state, v_label
        FROM media_library.media m
        JOIN account_platform.resources r ON r.id = m.id AND r.module = 'M02'
            AND r.kind = 'media' AND r.deleted_at IS NULL
        WHERE m.id = p_target_id;
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/media';
        END IF;

    ELSIF p_module = 'M02' AND p_target_type = 'album' THEN
        SELECT r.owner_id, 'active', a.title INTO v_owner, v_state, v_label
        FROM media_library.albums a
        JOIN account_platform.resources r ON r.id = a.id AND r.module = 'M02'
            AND r.kind = 'album' AND r.deleted_at IS NULL
        WHERE a.id = p_target_id;
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/media';
        END IF;

    ELSIF p_module = 'M03' AND p_target_type = 'place' THEN
        SELECT r.owner_id, CASE WHEN p.is_archived THEN 'archived'
            ELSE 'active' END, p.name
        INTO v_owner, v_state, v_label
        FROM food_places.places p
        JOIN account_platform.resources r ON r.id = p.id AND r.module = 'M03'
            AND r.kind = 'place' AND r.deleted_at IS NULL
        WHERE p.id = p_target_id;
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/places?id=' || p_target_id::TEXT;
        END IF;

    ELSIF p_module = 'M03' AND p_target_type = 'visit' THEN
        SELECT r.owner_id, 'active', p.name || ' · ' || v.visited_on::TEXT
        INTO v_owner, v_state, v_label
        FROM food_places.visits v
        JOIN food_places.places p ON p.id = v.place_id
        JOIN account_platform.resources r ON r.id = v.id AND r.module = 'M03'
            AND r.kind = 'visit' AND r.deleted_at IS NULL
        WHERE v.id = p_target_id;
        IF FOUND
            AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
            AND app_internal.m09_account_can_read_resource(p_actor, (SELECT place_id
            FROM food_places.visits WHERE id = p_target_id)) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/places/visits?id=' || p_target_id::TEXT;
        END IF;

    ELSIF p_module = 'M03' AND p_target_type = 'date_plan' THEN
        SELECT r.owner_id, dp.status, dp.name
        INTO v_owner, v_state, v_label
        FROM food_places.date_plans dp
        JOIN account_platform.resources r ON r.id = dp.id AND r.module = 'M03'
            AND r.kind = 'date_plan' AND r.deleted_at IS NULL
        WHERE dp.id = p_target_id;
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/places/plans?id=' || p_target_id::TEXT;
        END IF;

    ELSIF p_module = 'M04' AND p_target_type = 'trip' THEN
        SELECT r.owner_id, t.status, t.title
        INTO v_owner, v_state, v_label
        FROM travel_planner.trips t
        JOIN account_platform.resources r ON r.id = t.id AND r.module = 'M04'
            AND r.kind = 'trip' AND r.deleted_at IS NULL
        WHERE t.id = p_target_id;
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/trips/' || p_target_id::TEXT;
        END IF;

    ELSIF p_module = 'M04' AND p_target_type = 'activity' THEN
        SELECT r.owner_id, a.status, a.trip_id, a.title
        INTO v_owner, v_state, v_trip_id, v_label
        FROM travel_planner.activities a
        JOIN account_platform.resources r ON r.id = a.id AND r.module = 'M04'
            AND r.kind = 'activity' AND r.deleted_at IS NULL
        WHERE a.id = p_target_id;
        IF FOUND
            AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
            AND app_internal.m09_account_can_read_resource(p_actor, v_trip_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/trips/' || v_trip_id::TEXT;
        END IF;

    ELSIF p_module = 'M05' AND p_target_type = 'event' THEN
        SELECT e.owner_id, e.status, e.title
        INTO v_owner, v_state, v_label
        FROM couple_calendar.events e
        JOIN account_platform.resources r ON r.id = e.id AND r.module = 'M05'
            AND r.kind = 'event' AND r.deleted_at IS NULL
        WHERE e.id = p_target_id;
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/calendar/events/' || p_target_id::TEXT;
        END IF;

    ELSIF p_module = 'M05' AND p_target_type = 'anniversary' THEN
        SELECT a.owner_id, 'active', a.name
        INTO v_owner, v_state, v_label
        FROM couple_calendar.anniversaries a
        JOIN account_platform.resources r ON r.id = a.id AND r.module = 'M05'
            AND r.kind = 'anniversary' AND r.deleted_at IS NULL
        WHERE a.id = p_target_id;
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/calendar';
        END IF;

    ELSIF p_module = 'M06' AND p_target_type = 'wish' THEN
        SELECT r.owner_id, COALESCE(i.status, 'wishlisted'), i.title
        INTO v_owner, v_state, v_label
        FROM bucket_list.items i
        JOIN account_platform.resources r ON r.id = i.id AND r.module = 'M06'
            AND r.kind = 'wish' AND r.deleted_at IS NULL
        WHERE i.id = p_target_id;
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/bucket-list?id=' || p_target_id::TEXT;
        END IF;

    ELSIF p_module = 'M06' AND p_target_type = 'goal' THEN
        SELECT r.owner_id, g.state, i.title
        INTO v_owner, v_state, v_label
        FROM bucket_list.goals g
        JOIN bucket_list.items i ON i.id = g.id
        JOIN account_platform.resources r ON r.id = g.id AND r.module = 'M06'
            AND r.kind = 'goal' AND r.deleted_at IS NULL
        WHERE g.id = p_target_id;
        IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/bucket-list?id=' || p_target_id::TEXT;
        END IF;

    ELSIF p_module = 'M06' AND p_target_type = 'achievement' THEN
        SELECT a.owner_id, 'completed', a.title, COALESCE(a.goal_id, a.wish_id)
        INTO v_owner, v_state, v_label, v_acl_res_id
        FROM bucket_list.achievements a
        WHERE a.id = p_target_id;
        IF FOUND AND v_acl_res_id IS NOT NULL AND app_internal.m09_account_can_read_resource(p_actor,
            v_acl_res_id) THEN
            v_allowed := TRUE;
            v_href := '/bucket-list?id=' || v_acl_res_id::TEXT;
        END IF;

    ELSIF p_module = 'M07' AND p_target_type = 'expense' THEN
        SELECT r.owner_id, e.status, e.title, e.space_id
        INTO v_owner, v_state, v_label, v_space_id
        FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id = e.id AND r.module = 'M07'
            AND r.kind = 'expense' AND r.deleted_at IS NULL
        WHERE e.id = p_target_id;
        IF FOUND
            AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
            AND (v_space_id IS NULL OR app_internal.m09_account_can_read_resource(p_actor,
            v_space_id)) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/budget-savings';
        END IF;

    ELSIF p_module = 'M07' AND p_target_type = 'budget' THEN
        -- Hardened (REV-0091): enforce BOTH budget.space_id AND budget.trip_id ACL directly.
        SELECT r.owner_id, 'active', b.title, b.space_id, b.trip_id
        INTO v_owner, v_state, v_label, v_space_id, v_trip_id
        FROM budget_savings.budgets b
        JOIN account_platform.resources r ON r.id = b.id AND r.module = 'M07'
            AND r.kind = 'budget' AND r.deleted_at IS NULL
        WHERE b.id = p_target_id;
        IF FOUND
            AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
            AND (v_space_id IS NULL OR app_internal.m09_account_can_read_resource(p_actor,
            v_space_id))
            AND (v_trip_id IS NULL OR app_internal.m09_account_can_read_resource(p_actor, v_trip_id))
            THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/budget-savings';
        END IF;

    ELSIF p_module = 'M07' AND p_target_type = 'fund' THEN
        -- Hardened (REV-0091): enforce fund.space_id ACL directly inside resolver.
        SELECT r.owner_id, f.state, f.title, f.space_id
        INTO v_owner, v_state, v_label, v_space_id
        FROM budget_savings.funds f
        JOIN account_platform.resources r ON r.id = f.id AND r.module = 'M07'
            AND r.kind = 'fund' AND r.deleted_at IS NULL
        WHERE f.id = p_target_id;
        IF FOUND
            AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
            AND (v_space_id IS NULL OR app_internal.m09_account_can_read_resource(p_actor,
            v_space_id)) THEN
            v_allowed := TRUE;
            v_acl_res_id := p_target_id;
            v_href := '/budget-savings';
        END IF;

    ELSIF p_module = 'M08' AND p_target_type = 'moment' THEN
        SELECT m.owner_id, m.state, m.title
        INTO v_owner, v_state, v_label
        FROM special_moments.moments m
        JOIN account_platform.resources r ON r.id = m.id AND r.module = 'M08'
            AND r.kind = 'moment' AND r.deleted_at IS NULL
        WHERE m.id = p_target_id AND m.state = 'published';
        IF FOUND THEN
            IF p_actor = v_owner THEN
                v_allowed := TRUE;
            ELSIF p_session_hash IS NOT NULL THEN
                v_allowed := app_internal.m08_interaction_source_visible(p_session_hash, p_target_id);
            ELSE
                v_allowed := app_internal.m09_account_can_read_resource(p_actor, p_target_id)
                    AND EXISTS (
                    SELECT 1 FROM account_platform.resource_grants g
                    WHERE g.resource_id = p_target_id AND g.revoked_at IS NULL
                    AND g.grantee_id = p_actor
                    AND g.space_id = app_internal.m08_member_space(v_owner, p_actor)
                );
            END IF;
            IF v_allowed THEN
                v_acl_res_id := p_target_id;
                v_href := '/special-moments?moment=' || p_target_id::TEXT;
            END IF;
        END IF;

    ELSIF p_module = 'M08' AND p_target_type = 'milestone' THEN
        SELECT m.owner_id, m.state, m.title
        INTO v_owner, v_state, v_label
        FROM special_moments.milestones m
        JOIN account_platform.resources r ON r.id = m.id AND r.module = 'M08'
            AND r.kind = 'milestone' AND r.deleted_at IS NULL
        WHERE m.id = p_target_id AND m.state = 'published';
        IF FOUND THEN
            IF p_actor = v_owner THEN
                v_allowed := TRUE;
            ELSIF p_session_hash IS NOT NULL THEN
                v_allowed := app_internal.m08_interaction_source_visible(p_session_hash, p_target_id);
            ELSE
                v_allowed := app_internal.m09_account_can_read_resource(p_actor, p_target_id)
                    AND EXISTS (
                    SELECT 1 FROM account_platform.resource_grants g
                    WHERE g.resource_id = p_target_id AND g.revoked_at IS NULL
                    AND g.grantee_id = p_actor
                    AND g.space_id = app_internal.m08_member_space(v_owner, p_actor)
                );
            END IF;
            IF v_allowed THEN
                v_acl_res_id := p_target_id;
                v_href := '/special-moments';
            END IF;
        END IF;

    ELSIF p_module = 'M08' AND p_target_type = 'letter' THEN
        SELECT l.author_id, l.state, l.title
        INTO v_owner, v_state, v_label
        FROM special_moments.love_letters l
        JOIN account_platform.resources r ON r.id = l.id AND r.module = 'M08'
            AND r.kind = 'letter' AND r.deleted_at IS NULL
        WHERE l.id = p_target_id AND l.state = 'delivered';
        IF FOUND THEN
            IF p_actor = v_owner AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
                THEN
                v_allowed := EXISTS (
                    SELECT 1 FROM special_moments.love_letters l
                    WHERE l.id = p_target_id
                    AND l.space_id = app_internal.m08_member_space(l.author_id, l.recipient_id)
                );
                v_m08_auto_interact := v_allowed;
            ELSE
                IF p_session_hash IS NOT NULL THEN
                    v_m08_rec_visible := app_internal.m08_interaction_source_visible(p_session_hash,
                        p_target_id);
                ELSE
                    v_m08_rec_visible := app_internal.m09_account_can_read_resource(p_actor,
                        p_target_id)
                        AND EXISTS (
                        SELECT 1 FROM special_moments.love_letters l
                        JOIN special_moments.letter_recipient_state rs ON rs.letter_id = l.id
                        AND rs.recipient_id = p_actor
                        WHERE l.id = p_target_id AND l.state = 'delivered'
                        AND l.recipient_id = p_actor
                        AND l.space_id = app_internal.m08_member_space(l.author_id, p_actor)
                    );
                END IF;
                v_allowed := v_m08_rec_visible;
                v_m08_auto_interact := v_m08_rec_visible;
            END IF;
            IF v_allowed THEN
                v_acl_res_id := p_target_id;
                v_href := '/special-moments/letters/' || p_target_id::TEXT;
            END IF;
        END IF;

    ELSIF p_module = 'M08' AND p_target_type = 'surprise' THEN
        SELECT s.owner_id, s.state, s.title
        INTO v_owner, v_state, v_label
        FROM special_moments.secret_surprises s
        JOIN account_platform.resources r ON r.id = s.id AND r.module = 'M08'
            AND r.kind = 'surprise' AND r.deleted_at IS NULL
        WHERE s.id = p_target_id AND s.state = 'revealed';
        IF FOUND THEN
            IF p_actor = v_owner AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
                THEN
                v_allowed := EXISTS (
                    SELECT 1 FROM special_moments.secret_surprises s
                    WHERE s.id = p_target_id
                    AND s.space_id = app_internal.m08_member_space(s.owner_id, s.recipient_id)
                );
                v_m08_auto_interact := v_allowed;
            ELSE
                IF p_session_hash IS NOT NULL THEN
                    v_m08_rec_visible := app_internal.m08_interaction_source_visible(p_session_hash,
                        p_target_id);
                ELSE
                    v_m08_rec_visible := app_internal.m09_account_can_read_resource(p_actor,
                        p_target_id)
                        AND EXISTS (
                        SELECT 1 FROM special_moments.secret_surprises s
                        WHERE s.id = p_target_id AND s.state = 'revealed'
                        AND s.recipient_id = p_actor
                        AND s.space_id = app_internal.m08_member_space(s.owner_id, p_actor)
                    );
                END IF;
                v_allowed := v_m08_rec_visible;
                v_m08_auto_interact := v_m08_rec_visible;
            END IF;
            IF v_allowed THEN
                v_acl_res_id := p_target_id;
                v_href := '/special-moments/surprises/' || p_target_id::TEXT;
            END IF;
        END IF;

    ELSIF p_module = 'M08' AND p_target_type = 'time_capsule' THEN
        IF p_session_hash IS NOT NULL THEN
            v_allowed := app_internal.m08_interaction_source_visible(p_session_hash, p_target_id);
        ELSE
            v_allowed := app_internal.m09_m08_capsule_visible_for_account(p_actor, p_target_id);
        END IF;
        IF v_allowed THEN
            SELECT c.owner_id, 'opened', c.title
            INTO v_owner, v_state, v_label
            FROM special_moments.time_capsules c
            WHERE c.id = p_target_id;
            v_acl_res_id := p_target_id;
            v_m08_auto_interact := TRUE;
            v_href := '/special-moments/capsules/' || p_target_id::TEXT;
        END IF;

    ELSE
        RETURN QUERY SELECT FALSE, FALSE, FALSE, FALSE, FALSE, FALSE, NULL::UUID, 'unavailable'::TEXT,
            NULL::TEXT, NULL::TEXT, 'read_only'::TEXT, 0::BIGINT, NULL::TEXT, FALSE, FALSE;
        RETURN;
    END IF;

    IF NOT v_allowed THEN
        RETURN QUERY SELECT FALSE, FALSE, FALSE, FALSE, FALSE, FALSE, NULL::UUID, 'unavailable'::TEXT,
            NULL::TEXT, NULL::TEXT, 'read_only'::TEXT, 0::BIGINT, NULL::TEXT, FALSE, FALSE;
        RETURN;
    END IF;

    v_space_active := app_internal.m09_actor_active_in_resource_space(p_actor, v_owner);

    SELECT * INTO v_setting
    FROM couple_interaction.target_settings ts
    WHERE ts.source_module = p_module AND ts.target_type = p_target_type
        AND ts.target_id = p_target_id;
    IF FOUND THEN
        v_mode := v_setting.mode;
        v_mode_ver := v_setting.version;
    ELSE
        v_mode := CASE WHEN p_module = 'M07' THEN 'comments_only' ELSE 'both' END;
        v_mode_ver := 0;
    END IF;

    IF p_actor = v_owner THEN
        v_role := 'owner';
        v_can_manage := TRUE;
        v_src_react := TRUE;
        v_src_comment := TRUE;
    ELSE
        SELECT g.role INTO v_role
        FROM account_platform.resource_grants g
        WHERE g.resource_id = v_acl_res_id AND g.grantee_id = p_actor
            AND g.revoked_at IS NULL
        ORDER BY g.granted_at DESC
        LIMIT 1;

        SELECT * INTO v_cap
        FROM couple_interaction.source_capabilities sc
        WHERE sc.source_module = p_module AND sc.target_type = p_target_type
            AND sc.target_id = p_target_id AND sc.grantee_id = p_actor;
        IF FOUND THEN
            v_has_cap := TRUE;
            v_src_react := v_cap.can_react;
            v_src_comment := v_cap.can_comment;
        ELSIF v_role = 'commenter' THEN
            v_has_cap := TRUE;
            v_src_react := TRUE;
            v_src_comment := TRUE;
        ELSIF v_m08_auto_interact THEN
            v_role := COALESCE(v_role, 'recipient');
            v_has_cap := TRUE;
            v_src_react := TRUE;
            v_src_comment := TRUE;
        ELSE
            v_has_cap := FALSE;
            v_src_react := FALSE;
            v_src_comment := FALSE;
        END IF;
    END IF;

    IF NOT v_space_active THEN
        v_src_react := FALSE;
        v_src_comment := FALSE;
        v_can_manage := FALSE;
    END IF;

    RETURN QUERY SELECT
    TRUE,
        v_src_react,
        v_src_comment,
        (v_src_react AND v_mode IN ('both', 'reactions_only')),
        (v_src_comment AND v_mode IN ('both', 'comments_only')),
        v_can_manage,
        v_owner,
        v_state,
        v_label,
        v_href,
        v_mode,
        v_mode_ver,
        v_role,
        v_has_cap,
        v_space_active;
END;
$$;

CREATE FUNCTION app_internal.m09_resource_space_active(
    p_actor UUID,
    p_owner UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_lock BOOLEAN DEFAULT FALSE
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_acl_res_id UUID := p_target_id;
    v_space_id UUID := NULL;
    v_state TEXT;
    v_active_members INTEGER;
BEGIN
    IF p_actor IS NULL OR p_owner IS NULL OR p_target_id IS NULL THEN
        RETURN FALSE;
    END IF;

    IF p_module = 'M01' AND p_target_type = 'page' THEN
        SELECT p.book_id INTO v_acl_res_id FROM photobooks.pages p
            WHERE p.id = p_target_id;
        IF v_acl_res_id IS NULL THEN
            RETURN FALSE;
        END IF;
    ELSIF p_module = 'M06' AND p_target_type = 'achievement' THEN
        SELECT COALESCE(a.goal_id, a.wish_id) INTO v_acl_res_id FROM bucket_list.achievements a
            WHERE a.id = p_target_id;
        IF v_acl_res_id IS NULL THEN
            RETURN FALSE;
        END IF;
    END IF;

    IF p_module = 'M08' AND p_target_type = 'letter' THEN
        SELECT l.space_id INTO v_space_id FROM special_moments.love_letters l
            WHERE l.id = p_target_id;
    ELSIF p_module = 'M08' AND p_target_type = 'surprise' THEN
        SELECT s.space_id INTO v_space_id FROM special_moments.secret_surprises s
            WHERE s.id = p_target_id;
    ELSIF p_module = 'M08' AND p_target_type = 'time_capsule' THEN
        SELECT c.space_id INTO v_space_id FROM special_moments.time_capsules c
            WHERE c.id = p_target_id;
    ELSIF p_module = 'M08' AND p_target_type = 'moment' THEN
        SELECT m.space_id INTO v_space_id FROM special_moments.moments m
            WHERE m.id = p_target_id;
    ELSIF p_module = 'M08' AND p_target_type = 'milestone' THEN
        SELECT ms.space_id INTO v_space_id FROM special_moments.milestones ms
            WHERE ms.id = p_target_id;
    END IF;

    IF v_space_id IS NULL THEN
        IF p_actor <> p_owner THEN
            SELECT g.space_id INTO v_space_id
            FROM account_platform.resource_grants g
            WHERE g.resource_id = v_acl_res_id
                AND g.grantee_id = p_actor
                AND g.revoked_at IS NULL
            ORDER BY g.granted_at DESC
            LIMIT 1;
        ELSE
            SELECT g.space_id INTO v_space_id
            FROM account_platform.resource_grants g
            WHERE g.resource_id = v_acl_res_id
                AND g.revoked_at IS NULL
            ORDER BY g.granted_at DESC
            LIMIT 1;
        END IF;
    END IF;

    -- Purely private owner target has no governing Space.
    IF v_space_id IS NULL THEN
        RETURN p_actor = p_owner;
    END IF;

    IF p_lock THEN
        -- Lock accounts ordered by ID before couple_spaces to match disconnect_space ordering.
        PERFORM 1 FROM account_platform.couple_memberships m
        JOIN account_platform.accounts a ON a.id = m.account_id
        WHERE m.space_id = v_space_id
        ORDER BY a.id
        FOR SHARE OF a;
        SELECT s.state INTO v_state
        FROM account_platform.couple_spaces s
        WHERE s.id = v_space_id
        FOR SHARE;
    ELSE
        SELECT s.state INTO v_state
        FROM account_platform.couple_spaces s
        WHERE s.id = v_space_id;
    END IF;

    IF v_state IS DISTINCT FROM 'active' THEN
        RETURN FALSE;
    END IF;

    SELECT count(*) INTO v_active_members
    FROM account_platform.couple_memberships m
    JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
    WHERE m.space_id = v_space_id;

    RETURN v_active_members = 2;
END;
$$;

CREATE FUNCTION app_internal.m09_set_source_capability(
    p_session_hash TEXT,
    p_command UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_grantee_id UUID,
    p_can_react BOOLEAN,
    p_can_comment BOOLEAN,
    p_expected_version BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM app_internal.m09_lock_target_space(p_session_hash, p_module, p_target_type, p_target_id);
    RETURN app_internal.m09_set_source_capability_0407(
        p_session_hash, p_command, p_module, p_target_type, p_target_id,
        p_grantee_id, p_can_react, p_can_comment, p_expected_version
    );
END;
$$;

CREATE FUNCTION app_internal.m09_set_source_capability_0407(
    p_session_hash TEXT,
    p_command UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_grantee_id UUID,
    p_can_react BOOLEAN,
    p_can_comment BOOLEAN,
    p_expected_version BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_res record;
    v_grantee_res record;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_curr couple_interaction.source_capabilities%ROWTYPE;
    v_new_ver BIGINT;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL OR p_module IS NULL OR p_target_type IS NULL
        OR p_target_id IS NULL OR p_grantee_id IS NULL OR p_can_react IS NULL
        OR p_can_comment IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_expected_version IS NULL OR p_expected_version < 0 OR p_grantee_id = v_actor THEN
        RAISE EXCEPTION 'invalid input' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('m09:cap:' || p_module || ':' || p_target_type ||
        ':' || p_target_id::TEXT || ':' || p_grantee_id::TEXT, 0));

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_module, p_target_type, p_target_id, p_grantee_id, p_can_react, p_can_comment,
        p_expected_version
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'target.capability.set'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN app_internal.m09_read_target_policy(p_session_hash, p_module, p_target_type,
            p_target_id);
    END IF;

    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type,
        p_target_id);
    IF NOT v_res.allowed_view OR NOT v_res.can_manage_settings THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    -- Verify grantee is the active partner AND currently has allowed_view on this target (never elevate a non-viewer!).
    IF app_internal.m09_active_partner(v_actor) IS DISTINCT FROM p_grantee_id THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_grantee_res FROM app_internal.m09_resolve_target_for_account(p_grantee_id, NULL,
        p_module, p_target_type, p_target_id);
    IF NOT v_grantee_res.allowed_view THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_curr FROM couple_interaction.source_capabilities
    WHERE source_module = p_module AND target_type = p_target_type
        AND target_id = p_target_id AND grantee_id = p_grantee_id
    FOR UPDATE;

    IF COALESCE(v_curr.version, 0) <> p_expected_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '40001';
    END IF;

    IF NOT FOUND THEN
        v_new_ver := 1;
        INSERT INTO couple_interaction.source_capabilities(
            source_module, target_type, target_id, grantee_id, can_react, can_comment, granted_by,
            updated_at, version
        ) VALUES (
            p_module, p_target_type, p_target_id, p_grantee_id, p_can_react, p_can_comment, v_actor,
            app_internal.m09_now(), v_new_ver
        );
    ELSE
        v_new_ver := v_curr.version + 1;
        UPDATE couple_interaction.source_capabilities
        SET can_react = p_can_react, can_comment = p_can_comment, granted_by = v_actor,
            updated_at = app_internal.m09_now(), version = v_new_ver
        WHERE source_module = p_module AND target_type = p_target_type
            AND target_id = p_target_id AND grantee_id = p_grantee_id;
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M09', 'target.capability.set', v_fingerprint, p_target_id);

    PERFORM app_internal.m09_audit(
        v_actor, p_command, p_module, p_target_type, p_target_id, p_grantee_id,
        'target.capability.set', COALESCE(v_curr.version, 0), v_new_ver,
        jsonb_build_object('canReact', p_can_react, 'canComment', p_can_comment, 'grantRole',
        v_grantee_res.grant_role), 'ok'
    );

    RETURN app_internal.m09_read_target_policy(p_session_hash, p_module, p_target_type, p_target_id);
END;
$$;

CREATE FUNCTION app_internal.m09_set_target_mode(
    p_session_hash TEXT,
    p_command UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_mode TEXT,
    p_expected_version BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM app_internal.m09_lock_target_space(p_session_hash, p_module, p_target_type, p_target_id);
    RETURN app_internal.m09_set_target_mode_0407(
        p_session_hash, p_command, p_module, p_target_type, p_target_id, p_mode, p_expected_version
    );
END;
$$;

CREATE FUNCTION app_internal.m09_set_target_mode_0407(
    p_session_hash TEXT,
    p_command UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID,
    p_mode TEXT,
    p_expected_version BIGINT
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
    v_curr couple_interaction.target_settings%ROWTYPE;
    v_new_ver BIGINT;
BEGIN
    IF v_actor IS NULL OR p_command IS NULL OR p_module IS NULL OR p_target_type IS NULL
        OR p_target_id IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_mode NOT IN ('both', 'reactions_only', 'comments_only', 'read_only')
        OR p_expected_version IS NULL OR p_expected_version < 0 THEN
        RAISE EXCEPTION 'invalid input' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('m09:mode:' || p_module || ':' || p_target_type
        || ':' || p_target_id::TEXT, 0));

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array(p_module, p_target_type, p_target_id,
        p_mode, p_expected_version)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor
        AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M09' OR v_prior.action <> 'target.mode.set'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN app_internal.m09_read_target_policy(p_session_hash, p_module, p_target_type,
            p_target_id);
    END IF;

    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type,
        p_target_id);
    IF NOT v_res.allowed_view OR NOT v_res.can_manage_settings THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_curr FROM couple_interaction.target_settings
    WHERE source_module = p_module AND target_type = p_target_type
        AND target_id = p_target_id
    FOR UPDATE;

    IF COALESCE(v_curr.version, 0) <> p_expected_version THEN
        RAISE EXCEPTION 'version conflict' USING ERRCODE = '40001';
    END IF;

    IF NOT FOUND THEN
        v_new_ver := 1;
        INSERT INTO couple_interaction.target_settings(source_module, target_type, target_id, mode,
            updated_by, updated_at, version)
        VALUES (p_module, p_target_type, p_target_id, p_mode, v_actor, app_internal.m09_now(),
            v_new_ver);
    ELSE
        v_new_ver := v_curr.version + 1;
        UPDATE couple_interaction.target_settings
        SET mode = p_mode, updated_by = v_actor, updated_at = app_internal.m09_now(), version =
            v_new_ver
        WHERE source_module = p_module AND target_type = p_target_type
            AND target_id = p_target_id;
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M09', 'target.mode.set', v_fingerprint, p_target_id);

    PERFORM app_internal.m09_audit(
        v_actor, p_command, p_module, p_target_type, p_target_id, p_target_id,
        'target.mode.set', COALESCE(v_curr.version, 0), v_new_ver,
        jsonb_build_object('mode', p_mode, 'sourceState', v_res.target_state), 'ok'
    );

    RETURN app_internal.m09_read_target_policy(p_session_hash, p_module, p_target_type, p_target_id);
END;
$$;

CREATE FUNCTION app_internal.m09_target_extra_acl(
    p_actor UUID,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE
    WHEN p_module = 'M07' AND p_target_type = 'fund' THEN NOT EXISTS (
        SELECT 1 FROM budget_savings.funds f
        WHERE f.id = p_target_id
        AND f.space_id IS NOT NULL
        AND NOT app_internal.m09_account_can_read_resource(p_actor, f.space_id)
    )
    ELSE TRUE
    END;
$$;

CREATE FUNCTION app_internal.m09_resolve_target(
    p_session_hash TEXT,
    p_module TEXT,
    p_target_type TEXT,
    p_target_id UUID
)
RETURNS TABLE(
    allowed_view BOOLEAN,
    source_can_react BOOLEAN,
    source_can_comment BOOLEAN,
    can_react BOOLEAN,
    can_comment BOOLEAN,
    can_manage_settings BOOLEAN,
    owner_id UUID,
    target_state TEXT,
    safe_label TEXT,
    link_href TEXT,
    mode TEXT,
    mode_version BIGINT,
    grant_role TEXT,
    has_explicit_capability BOOLEAN,
    space_active BOOLEAN
)
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT * FROM app_internal.m09_resolve_target_for_account(
        app_internal.session_actor(p_session_hash),
        p_session_hash,
        p_module,
        p_target_type,
        p_target_id
    );
$$;
