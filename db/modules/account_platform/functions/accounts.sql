-- Account Platform / Accounts

CREATE FUNCTION app_internal.deactivate_my_account(
    p_session_hash TEXT,
    p_provider_token TEXT,
    p_command UUID,
    p_confirmed BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_req_id UUID;
    v_revoked_sessions INTEGER := 0;
BEGIN
    IF p_command IS NULL OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'explicit deactivation confirmation required'
            USING ERRCODE = '22023';
    END IF;

    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    -- Lock account and verify fresh signed step-up proof (password <= 300s + MFA aal2 if enrolled).
    PERFORM 1 FROM account_platform.accounts WHERE id = v_actor FOR UPDATE;
    IF app_internal.disconnect_actor(p_session_hash, p_provider_token) IS DISTINCT
        FROM v_actor THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array('account.deactivate', v_actor)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M10' OR v_prior.action <> 'account.deactivate'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN jsonb_build_object(
            'requestId', v_prior.result_ref,
            'accountState', 'deactivated',
            'status', 'active_deactivated',
            'reportedDeleted', FALSE
        );
    END IF;

    UPDATE account_platform.accounts
    SET state = 'deactivated'
    WHERE id = v_actor AND state = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'account state conflict' USING ERRCODE = '23505';
    END IF;

    WITH changed AS (
        UPDATE account_platform.sessions
        SET revoked_at = clock_timestamp()
        WHERE account_id = v_actor AND revoked_at IS NULL
        RETURNING id, account_id, revoked_at
    )
    INSERT INTO account_platform.session_revocations(session_id, actor_id, revoked_at, reason)
    SELECT id, account_id, revoked_at, 'account_inactive' FROM changed;
    GET DIAGNOSTICS v_revoked_sessions = ROW_COUNT;

    v_req_id := gen_random_uuid();
    INSERT INTO account_platform.account_lifecycle_requests(
        id, account_id, request_type, status, policy_lock_reason, command_id
    )
    VALUES (
        v_req_id, v_actor, 'deactivate', 'active_deactivated', NULL, p_command
    );

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M10', 'account.deactivate', v_fingerprint, v_req_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', 'account.deactivate', v_actor);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', v_actor, 1, 'account.deactivated');

    RETURN jsonb_build_object(
        'requestId', v_req_id,
        'accountState', 'deactivated',
        'status', 'active_deactivated',
        'sessionsRevoked', v_revoked_sessions,
        'reportedDeleted', FALSE
    );
END;
$$;

CREATE FUNCTION app_internal.guard_upload_intent()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF (to_jsonb(NEW)-'media_id'-'completed_at'-'cancelled_at'-'reused') IS DISTINCT
        FROM
    (to_jsonb(OLD)-'media_id'-'completed_at'-'cancelled_at'-'reused')
        OR OLD.media_id IS NOT NULL OR OLD.cancelled_at IS NOT NULL
        OR NOT ((NEW.media_id IS NOT NULL AND NEW.completed_at IS NOT NULL
        AND NEW.cancelled_at IS NULL)
        OR (NEW.media_id IS NULL AND NEW.completed_at IS NULL AND NEW.cancelled_at IS NOT NULL
        AND NOT NEW.reused)) THEN
        RAISE EXCEPTION 'immutable upload intent' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.keep_upload_separate(
    p_session_hash TEXT,
    p_upload UUID,
    p_confirmed BOOLEAN
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    item media_library.upload_items%ROWTYPE;
    decision UUID;
BEGIN
    IF p_confirmed IS DISTINCT FROM TRUE OR p_upload IS NULL THEN
        RAISE EXCEPTION 'explicit separate decision required' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO item FROM media_library.upload_items WHERE id = p_upload
        AND owner_id = actor FOR UPDATE;
    IF NOT FOUND OR item.cancelled_at IS NOT NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF item.reused THEN
        RAISE EXCEPTION 'already reused' USING ERRCODE = '23505';
    END IF;
    IF EXISTS (SELECT 1 FROM media_library.upload_separate_decisions
        WHERE upload_id = p_upload) THEN
        RETURN;
    END IF;
    IF item.media_id IS NOT NULL THEN
        RAISE EXCEPTION 'already completed' USING ERRCODE = '23505';
    END IF;
    INSERT INTO media_library.upload_separate_decisions(upload_id)
        VALUES (p_upload) RETURNING command_id INTO decision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, decision, 'M02', 'upload.keep_separate', encode(sha256(convert_to(p_upload::TEXT,
        'UTF8')), 'hex'), p_upload);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, decision, 'M02', 'upload.keep_separate', p_upload);
END;
$$;

CREATE FUNCTION app_internal.list_anniversaries(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    name TEXT,
    anniversary_type TEXT,
    original_date DATE,
    reference_timezone TEXT,
    yearly BOOLEAN,
    feb_29_policy TEXT,
    counter_mode TEXT,
    local_today DATE,
    days_elapsed INTEGER,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT a.id, a.name, a.anniversary_type, a.original_date, a.reference_timezone, a.yearly,
        a.feb_29_policy, a.counter_mode, (statement_timestamp() AT TIME ZONE a.reference_timezone)::DATE,
        GREATEST(((statement_timestamp() AT TIME ZONE a.reference_timezone)::DATE-a.original_date),
        0)::INTEGER,
        a.created_at, a.updated_at, a.version
    FROM couple_calendar.anniversaries a JOIN account_platform.resources r ON r.id = a.id
    WHERE r.module = 'M05' AND r.kind = 'anniversary' AND app_internal.can_read_resource(
        p_session_hash, a.id)
    ORDER BY a.original_date, a.id
$$;

CREATE FUNCTION app_internal.list_my_privacy_overview(p_session_hash TEXT)
RETURNS TABLE(
    resource_id UUID,
    module TEXT,
    kind TEXT,
    access_mode TEXT,
    grant_id UUID,
    grantee_id UUID,
    recipient_id UUID,
    recipient_name TEXT,
    role TEXT,
    space_id UUID,
    space_state TEXT,
    granted_at TIMESTAMP WITH TIME ZONE,
    has_more BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH fetched AS (
        SELECT
        r.id AS resource_id,
        r.module,
        r.kind,
        r.access_mode,
        g.id AS grant_id,
        g.grantee_id,
        g.grantee_id AS recipient_id,
        CASE
        WHEN a.state = 'active' AND s.state NOT IN ('closed', 'archived')
        THEN p.display_name
        ELSE NULL
        END AS recipient_name,
        g.role,
        g.space_id,
        s.state AS space_state,
        g.granted_at,
        row_number() OVER (ORDER BY g.granted_at DESC, g.id DESC) AS rn
        FROM account_platform.resources r
        JOIN account_platform.resource_grants g ON g.resource_id = r.id
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        JOIN account_platform.accounts a ON a.id = g.grantee_id
        LEFT JOIN account_platform.profiles p ON p.user_id = g.grantee_id
        WHERE r.owner_id = app_internal.session_actor(p_session_hash)
        AND r.deleted_at IS NULL
        AND g.revoked_at IS NULL
        ORDER BY g.granted_at DESC, g.id DESC
        LIMIT 101
    ),
        meta AS (
        SELECT count(*) > 100 AS truncated FROM fetched
    )
    SELECT
    f.resource_id, f.module, f.kind, f.access_mode, f.grant_id,
        f.grantee_id, f.recipient_id, f.recipient_name, f.role,
        f.space_id, f.space_state, f.granted_at, m.truncated AS has_more
    FROM fetched f
    CROSS JOIN meta m
    WHERE f.rn <= 100
    ORDER BY f.rn;
$$;

CREATE FUNCTION app_internal.read_account_lifecycle_status(p_session_hash TEXT)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_account_state TEXT;
    v_space JSONB := NULL;
    v_req JSONB := NULL;
    v_owned_resources BIGINT := 0;
    v_shared_books BIGINT := 0;
    v_published_books BIGINT := 0;
    v_confirmed_obligations BIGINT := 0;
    v_sealed_capsules BIGINT := 0;
    v_active_sessions BIGINT := 0;
BEGIN
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    SELECT state INTO v_account_state
    FROM account_platform.accounts
    WHERE id = v_actor;
    IF v_account_state IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    SELECT jsonb_build_object(
        'id', s.id,
        'state', s.state,
        'version', s.version::TEXT,
        'partnerId', partner.account_id
    )
    INTO v_space
    FROM account_platform.couple_memberships own
    JOIN account_platform.couple_spaces s ON s.id = own.space_id
    JOIN account_platform.couple_memberships partner
    ON partner.space_id = s.id AND partner.account_id <> v_actor
    LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
    WHERE own.account_id = v_actor
        AND (
        s.state = 'active'
        OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > clock_timestamp())
    )
    ORDER BY (s.state = 'active') DESC, s.created_at DESC, s.id DESC
    LIMIT 1;

    SELECT jsonb_build_object(
        'id', r.id,
        'requestType', r.request_type,
        'status', r.status,
        'policyLockReason', r.policy_lock_reason,
        'disconnectedSpaceId', r.disconnected_space_id,
        'requestedAt', r.requested_at
    )
    INTO v_req
    FROM account_platform.account_lifecycle_requests r
    WHERE r.account_id = v_actor
    ORDER BY r.requested_at DESC, r.id DESC
    LIMIT 1;

    SELECT count(*)::BIGINT INTO v_owned_resources
    FROM account_platform.resources
    WHERE owner_id = v_actor AND deleted_at IS NULL;

    SELECT count(DISTINCT pb.id)::BIGINT INTO v_shared_books
    FROM photobooks.photobooks pb
    JOIN account_platform.resources r ON r.id = pb.id AND r.deleted_at IS NULL
    WHERE pb.owner_id = v_actor
        AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        WHERE g.resource_id = pb.id AND g.grantee_id <> v_actor AND g.revoked_at IS NULL
    );

    SELECT count(*)::BIGINT INTO v_published_books
    FROM photobooks.photobooks pb
    JOIN account_platform.resources r ON r.id = pb.id AND r.deleted_at IS NULL
    WHERE pb.owner_id = v_actor AND pb.published_publication_id IS NOT NULL;

    SELECT
    (
        SELECT count(*)::BIGINT
        FROM budget_savings.settlements st
        WHERE (st.sender_id = v_actor OR st.receiver_id = v_actor)
        AND st.status = 'confirmed'
    ) + (
        SELECT count(*)::BIGINT
        FROM budget_savings.expenses ex
        WHERE ex.status = 'confirmed'
        AND (
        ex.payer_id = v_actor
        OR EXISTS (
        SELECT 1 FROM budget_savings.expense_allocations ea
        WHERE ea.expense_id = ex.id AND ea.account_id = v_actor
    )
    )
    )
    INTO v_confirmed_obligations;

    SELECT count(*)::BIGINT INTO v_sealed_capsules
    FROM special_moments.time_capsules c
    JOIN account_platform.resources r ON r.id = c.id AND r.deleted_at IS NULL
    WHERE c.owner_id = v_actor AND c.state = 'sealed';

    SELECT count(*)::BIGINT INTO v_active_sessions
    FROM account_platform.sessions
    WHERE account_id = v_actor AND revoked_at IS NULL AND expires_at > clock_timestamp();

    RETURN jsonb_build_object(
        'accountId', v_actor,
        'accountState', v_account_state,
        'reportedDeleted', FALSE,
        'activeSpace', v_space,
        'latestRequest', v_req,
        'policyLock', jsonb_build_object(
        'finalPurgeBlocked', TRUE,
        'policyIds', jsonb_build_array('OP-01', 'OP-02'),
        'reason', 'OP-01/OP-02 POLICY_BLOCKED'
    ),
        'impact', jsonb_build_object(
        'ownedResources', v_owned_resources,
        'sharedPhotobooks', v_shared_books,
        'publishedPhotobooksPreserved', v_published_books,
        'confirmedObligationsPreserved', v_confirmed_obligations,
        'sealedCapsulesPausedOnDelete', v_sealed_capsules,
        'activeSessionsToRevoke', v_active_sessions
    )
    );
END;
$$;

CREATE FUNCTION app_internal.read_storage_overview(p_session_hash TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_media JSONB;
    v_modules JSONB;
    v_trash_count BIGINT := 0;
BEGIN
    IF v_actor IS NULL THEN
        RETURN NULL;
    END IF;

    -- Reuse M02 owner-only storage dashboard (never leaks Partner bytes or Secret assets).
    SELECT jsonb_build_object(
        'photoCount', COALESCE(d.photo_count, 0),
        'videoCount', COALESCE(d.video_count, 0),
        'logicalAssetCount', COALESCE(d.logical_asset_count, 0),
        'trashAssetCount', COALESCE(d.trash_asset_count, 0),
        'originalBytes', COALESCE(d.original_bytes, 0),
        'previewVariantBytes', COALESCE(d.preview_variant_bytes, 0),
        'trashBytes', COALESCE(d.trash_bytes, 0),
        'totalBytes', COALESCE(d.total_bytes, 0)
    )
    INTO v_media
    FROM app_internal.media_storage_dashboard(p_session_hash) d;
    IF v_media IS NULL THEN
        v_media := jsonb_build_object(
            'photoCount', 0, 'videoCount', 0, 'logicalAssetCount', 0, 'trashAssetCount', 0,
            'originalBytes', 0, 'previewVariantBytes', 0, 'trashBytes', 0, 'totalBytes', 0
        );
    END IF;

    -- Cross-module visible item counts (strictly excludes unauthorized, deleted, and conditional/Secret items).
    WITH counts AS (
        SELECT r.module, count(*)::BIGINT AS item_count
        FROM account_platform.resources r
        WHERE r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, r.id)
        AND (
        r.module <> 'M01'
        OR r.kind <> 'photobook'
        OR r.owner_id = v_actor
        OR EXISTS (
        SELECT 1 FROM photobooks.photobooks pb
        WHERE pb.id = r.id AND pb.status = 'published' AND pb.published_publication_id IS NOT NULL
    )
        OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE g.resource_id = r.id AND g.grantee_id = v_actor
        AND g.role = 'editor' AND g.revoked_at IS NULL
        AND (
        s.state = 'active'
        OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > clock_timestamp())
    )
    )
    )
        AND (
        r.module <> 'M01'
        OR r.kind <> 'diary_entry'
        OR r.owner_id = v_actor
        OR EXISTS (
        SELECT 1 FROM photobooks.diary_entries de
        WHERE de.id = r.id AND de.status = 'published'
    )
    )
        GROUP BY r.module
    ),
        mods(module) AS (
        VALUES ('M01'), ('M02'), ('M03'), ('M04'), ('M05'), ('M06'), ('M07'), ('M08')
    )
    SELECT jsonb_object_agg(m.module, COALESCE(c.item_count, 0) ORDER BY m.module)
    INTO v_modules
    FROM mods m
    LEFT JOIN counts c ON c.module = m.module;

    -- M09 visible comments count (caller's own active comments on currently readable targets).
    v_modules := v_modules || jsonb_build_object(
        'M09',
        (
        SELECT count(*)::BIGINT
        FROM couple_interaction.comments
        cm
        WHERE cm.author_id = v_actor
        AND cm.state = 'active'
        AND app_internal.m09_target_extra_acl(v_actor, cm.source_module, cm.target_type, cm.target_id)
        AND EXISTS (
        SELECT 1
        FROM app_internal.m09_resolve_target(p_session_hash, cm.source_module, cm.target_type, cm.target_id)
        rt
        WHERE rt.allowed_view
    )
    )
    );

    SELECT count(*)::BIGINT INTO v_trash_count
    FROM account_platform.trashed_items t
    WHERE t.owner_id = v_actor AND t.state = 'trashed';

    RETURN jsonb_build_object(
        'accountId', v_actor,
        'media', v_media,
        'moduleCounts', v_modules,
        'trashCount', v_trash_count,
        'excludesPartnerPrivate', TRUE,
        'excludesUnopenedSecrets', TRUE
    );
END;
$$;

CREATE FUNCTION app_internal.request_account_deletion(
    p_session_hash TEXT,
    p_provider_token TEXT,
    p_command UUID,
    p_confirmed BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_active_space UUID := NULL;
    v_rechecked_space UUID := NULL;
    v_disconnected_space UUID := NULL;
    v_revision BIGINT;
    v_req_id UUID;
    v_revoked_sessions INTEGER := 0;
    v_revoked_grants INTEGER := 0;
BEGIN
    IF p_command IS NULL OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'explicit deletion confirmation required' USING ERRCODE = '22023';
    END IF;

    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    -- Check if actor belongs to an active Space; lock all Space accounts in ascending ID order (matches 0037).
    SELECT s.id INTO v_active_space
    FROM account_platform.couple_memberships m
    JOIN account_platform.couple_spaces s ON s.id = m.space_id
    WHERE m.account_id = v_actor AND s.state = 'active'
    ORDER BY s.created_at DESC, s.id DESC
    LIMIT 1;

    IF v_active_space IS NOT NULL THEN
        PERFORM 1 FROM account_platform.accounts
        WHERE id IN (SELECT account_id FROM account_platform.couple_memberships
            WHERE space_id = v_active_space)
        ORDER BY id FOR UPDATE;
    ELSE
        PERFORM 1 FROM account_platform.accounts WHERE id = v_actor FOR UPDATE;
    END IF;

    IF app_internal.disconnect_actor(p_session_hash, p_provider_token) IS DISTINCT
        FROM v_actor THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    -- Re-check active Space membership AFTER acquiring account locks to prevent TOCTOU race
    -- with a concurrent confirm_pairing() commit (no extra lock added to avoid lock-order inversion).
    SELECT s.id INTO v_rechecked_space
    FROM account_platform.couple_memberships m
    JOIN account_platform.couple_spaces s ON s.id = m.space_id
    WHERE m.account_id = v_actor AND s.state = 'active'
    ORDER BY s.created_at DESC, s.id DESC
    LIMIT 1;
    IF v_rechecked_space IS DISTINCT FROM v_active_space THEN
        RAISE EXCEPTION 'active space conflict' USING ERRCODE = '40001';
    END IF;

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array('account.delete_request', v_actor)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M10' OR v_prior.action <> 'account.delete_request'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN jsonb_build_object(
            'requestId', v_prior.result_ref,
            'accountState', 'deletion_requested',
            'status', 'pending_policy_lock',
            'policyLockReason', 'OP-01/OP-02 POLICY_BLOCKED',
            'reportedDeleted', FALSE
        );
    END IF;

    -- Record command receipt BEFORE inserting outbox rows (outbox_actor_id_command_id_fkey).
    v_req_id := gen_random_uuid();
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M10', 'account.delete_request', v_fingerprint, v_req_id);

    -- Atomically freeze active Couple Space if still active after lock acquisition.
    IF v_active_space IS NOT NULL THEN
        PERFORM 1 FROM account_platform.couple_spaces
        WHERE id = v_active_space AND state = 'active' FOR UPDATE;
        IF FOUND THEN
            INSERT INTO account_platform.space_disconnects(space_id, initiated_by)
            VALUES (v_active_space, v_actor);
            UPDATE account_platform.couple_spaces SET state = 'disconnecting'
                WHERE id = v_active_space;
            UPDATE account_platform.couple_spaces SET state = 'frozen'
                WHERE id = v_active_space RETURNING version INTO v_revision;
            UPDATE account_platform.pairing_invitations
            SET state = 'revoked', ended_at = clock_timestamp()
            WHERE state IN ('pending', 'awaiting_confirmation')
                AND (
                creator_id IN (SELECT account_id FROM account_platform.couple_memberships
                WHERE space_id = v_active_space)
                OR accepted_by IN (SELECT account_id FROM account_platform.couple_memberships
                WHERE space_id = v_active_space)
            );
            INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
                source_revision, event_type)
            VALUES (gen_random_uuid(), v_actor, p_command, 'M10', v_active_space, v_revision,
                'space.disconnected');
            v_disconnected_space := v_active_space;
        END IF;
    END IF;

    -- Revoke any remaining pending pairing invitations involving caller.
    UPDATE account_platform.pairing_invitations
    SET state = 'revoked', ended_at = clock_timestamp()
    WHERE state IN ('pending', 'awaiting_confirmation')
        AND (creator_id = v_actor OR accepted_by = v_actor);

    -- Revoke caller-granted non-preserved active grants; strictly preserve Partner contributions,
    -- Published Photobooks, M08 delivered letters, and confirmed M07 financial obligations (QA-30).
    UPDATE account_platform.resource_grants g
    SET revoked_at = clock_timestamp()
    FROM account_platform.resources r
    WHERE g.resource_id = r.id
        AND r.owner_id = v_actor
        AND g.revoked_at IS NULL
        AND NOT (
        r.module = 'M01' AND r.kind = 'photobook' AND EXISTS (
        SELECT 1 FROM photobooks.photobooks pb
        WHERE pb.id = r.id AND (
        pb.published_publication_id IS NOT NULL
        OR app_internal.photobook_has_partner_contribution(pb.id, r.owner_id)
    )
    )
    )
        AND NOT (
        r.module = 'M07' AND r.kind = 'expense' AND EXISTS (
        SELECT 1 FROM budget_savings.expenses ex
        WHERE ex.id = r.id AND ex.status = 'confirmed'
    )
    )
        AND NOT (
        r.module = 'M08' AND r.kind = 'letter' AND EXISTS (
        SELECT 1 FROM special_moments.love_letters l
        WHERE l.id = r.id AND l.state = 'delivered'
    )
    );
    GET DIAGNOSTICS v_revoked_grants = ROW_COUNT;

    -- Transition account from active to deletion_requested (NEVER 'deleted' while pending_policy_lock!).
    -- Note: deactivated accounts cannot hold active sessions per session_actor/disconnect_actor policy.
    UPDATE account_platform.accounts
    SET state = 'deletion_requested'
    WHERE id = v_actor AND state = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'account state conflict' USING ERRCODE = '23505';
    END IF;

    -- Revoke all sessions belonging to caller and record session_revocations audit rows.
    WITH changed AS (
        UPDATE account_platform.sessions
        SET revoked_at = clock_timestamp()
        WHERE account_id = v_actor AND revoked_at IS NULL
        RETURNING id, account_id, revoked_at
    )
    INSERT INTO account_platform.session_revocations(session_id, actor_id, revoked_at, reason)
    SELECT id, account_id, revoked_at, 'account_inactive' FROM changed;
    GET DIAGNOSTICS v_revoked_sessions = ROW_COUNT;

    INSERT INTO account_platform.account_lifecycle_requests(
        id, account_id, request_type, status, policy_lock_reason, disconnected_space_id, command_id
    )
    VALUES (
        v_req_id, v_actor, 'delete_request', 'pending_policy_lock', 'OP-01/OP-02 POLICY_BLOCKED',
        v_disconnected_space, p_command
    );

    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', 'account.delete_request', v_actor);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', v_actor, 1, 'account.deletion_requested');

    RETURN jsonb_build_object(
        'requestId', v_req_id,
        'accountState', 'deletion_requested',
        'status', 'pending_policy_lock',
        'policyLockReason', 'OP-01/OP-02 POLICY_BLOCKED',
        'disconnectedSpaceId', v_disconnected_space,
        'revokedGrantsCount', v_revoked_grants,
        'sessionsRevoked', v_revoked_sessions,
        'reportedDeleted', FALSE
    );
END;
$$;
