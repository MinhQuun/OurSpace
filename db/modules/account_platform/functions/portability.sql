-- Account Platform / Portability

CREATE FUNCTION app_internal.approve_restore_job(
    p_session_hash TEXT,
    p_command UUID,
    p_restore_job UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_job account_platform.restore_jobs%ROWTYPE;
    v_src_job account_platform.backup_jobs%ROWTYPE;
    v_manifest account_platform.backup_manifests%ROWTYPE;
    v_computed_sha TEXT;
BEGIN
    IF p_command IS NULL OR p_restore_job IS NULL THEN
        RAISE EXCEPTION 'invalid restore approval' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = v_actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array('restore.approve', p_restore_job)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M10' OR v_prior.action <> 'restore.job.approve'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN v_prior.result_ref;
    END IF;

    SELECT * INTO v_job FROM account_platform.restore_jobs WHERE id = p_restore_job FOR UPDATE;
    IF NOT FOUND OR v_job.status <> 'pending_approval' OR v_job.space_id IS NULL THEN
        RAISE EXCEPTION 'restore job unavailable' USING ERRCODE = '23505';
    END IF;

    -- D31: requester CANNOT approve their own shared/full_system restore!
    IF v_job.account_id = v_actor THEN
        RAISE EXCEPTION 'dual control required' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.couple_spaces s ON s.id = m.space_id
        WHERE m.space_id = v_job.space_id AND m.account_id = v_actor
        AND s.state IN ('active', 'disconnecting', 'frozen')
    ) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_src_job FROM account_platform.backup_jobs
    WHERE id = v_job.source_job_id AND status = 'completed';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'source backup unavailable' USING ERRCODE = '23505';
    END IF;
    SELECT * INTO v_manifest FROM account_platform.backup_manifests
        WHERE job_id = v_job.source_job_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'source backup manifest missing' USING ERRCODE = '23505';
    END IF;
    v_computed_sha := encode(sha256(convert_to(v_manifest.manifest::TEXT, 'UTF8')), 'hex');
    IF v_computed_sha <> v_manifest.manifest_sha256 OR v_src_job.result_ref <> v_manifest.manifest_sha256
        THEN
        RAISE EXCEPTION 'source backup manifest corrupted' USING ERRCODE = '23505';
    END IF;

    UPDATE account_platform.restore_jobs
    SET status = 'approved',
        approved_by = v_actor,
        approved_at = clock_timestamp(),
        integrity_verified = TRUE
    WHERE id = p_restore_job;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M10', 'restore.job.approve', v_fingerprint, p_restore_job);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', 'restore.job.approve', p_restore_job);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', p_restore_job, 1, 'restore.job.approved');

    RETURN p_restore_job;
END;
$$;

CREATE FUNCTION app_internal.create_account_export_artifact(
    p_session_hash TEXT,
    p_command UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    artifact UUID;
    fingerprint TEXT := encode(sha256(convert_to('m10.account_profile_preferences:v1', 'UTF8')),
        'hex');
BEGIN
    IF p_command IS NULL THEN
        RAISE EXCEPTION 'invalid command' USING ERRCODE = '22023';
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
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'account.export.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    INSERT INTO account_platform.account_export_artifacts(account_id, section, payload)
    VALUES (actor, 'm10.account_profile_preferences', convert_to(app_internal.export_my_account_section
        (p_session_hash)::TEXT, 'UTF8'))
    RETURNING id INTO artifact;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'account.export.create', fingerprint, artifact);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'account.export.create', artifact);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', artifact, 1, 'account.export.created');
    RETURN artifact;
END;
$$;

CREATE FUNCTION app_internal.create_backup_job(
    p_session_hash TEXT,
    p_command UUID,
    p_scope TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_space UUID := NULL;
    v_job_id UUID;
    v_manifest JSONB;
    v_sha TEXT;
    v_dep_count INTEGER := 0;
    v_m01_pub BIGINT;
    v_m02_media BIGINT;
    v_m05_events BIGINT;
    v_m06_links BIGINT;
    v_m07_exp BIGINT;
    v_m07_set BIGINT;
    v_m07_funds BIGINT;
    v_m08_capsules JSONB;
    v_m09_comments BIGINT;
    v_active_grants BIGINT;
    v_trash_count BIGINT;
BEGIN
    IF p_command IS NULL OR p_scope NOT IN ('personal', 'shared', 'full_system') THEN
        RAISE EXCEPTION 'invalid backup job' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = v_actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array('backup.v2', p_scope)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M10' OR v_prior.action <> 'backup.job.create'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN v_prior.result_ref;
    END IF;

    IF p_scope IN ('shared', 'full_system') THEN
        SELECT s.id INTO v_space
        FROM account_platform.couple_spaces s
        JOIN account_platform.couple_memberships m ON m.space_id = s.id
            AND m.account_id = v_actor
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE s.state = 'active'
            OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > clock_timestamp())
        ORDER BY (s.state = 'active') DESC, s.created_at DESC, s.id DESC
        LIMIT 1;
        IF v_space IS NULL THEN
            RAISE EXCEPTION 'space required for shared or full_system backup'
                USING ERRCODE = '42501';
        END IF;
    ELSE
        v_space := NULL;
    END IF;

    SELECT count(*)::BIGINT INTO v_m01_pub
    FROM photobooks.photobooks pb
    JOIN account_platform.resources r ON r.id = pb.id AND r.deleted_at IS NULL
    WHERE pb.published_publication_id IS NOT NULL
        AND app_internal.can_read_resource(p_session_hash, pb.id);

    SELECT count(*)::BIGINT INTO v_m02_media
    FROM media_library.media m
    JOIN account_platform.resources r ON r.id = m.id AND r.deleted_at IS NULL
    WHERE app_internal.can_read_resource(p_session_hash, m.id);

    SELECT count(*)::BIGINT INTO v_m05_events
    FROM couple_calendar.events e
    JOIN account_platform.resources r ON r.id = e.id AND r.deleted_at IS NULL
        AND r.access_mode = 'standard'
    WHERE app_internal.can_read_resource(p_session_hash, e.id);

    SELECT count(*)::BIGINT INTO v_m06_links
    FROM bucket_list.calendar_links cl
    JOIN account_platform.resources r ON r.id = cl.goal_id AND r.deleted_at IS NULL
    WHERE app_internal.can_read_resource(p_session_hash, cl.goal_id);

    SELECT count(*)::BIGINT INTO v_m07_exp
    FROM budget_savings.expenses ex
    JOIN account_platform.resources r ON r.id = ex.id AND r.deleted_at IS NULL
    WHERE ex.status = 'confirmed' AND app_internal.can_read_resource(p_session_hash, ex.id);

    SELECT count(*)::BIGINT INTO v_m07_set
    FROM budget_savings.settlements st
    WHERE (v_space IS NOT NULL AND st.space_id = v_space)
        OR st.sender_id = v_actor OR st.receiver_id = v_actor;

    SELECT count(*)::BIGINT INTO v_m07_funds
    FROM budget_savings.funds f
    JOIN account_platform.resources r ON r.id = f.id AND r.deleted_at IS NULL
    WHERE app_internal.can_read_resource(p_session_hash, f.id);

    -- M08 sealed/paused metadata ONLY (owner-scoped; zero plaintext body!).
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', c.id,
        'state', c.state,
        'unlockAt', c.unlock_at,
        'version', c.version
    ) ORDER BY c.id), '[]'::JSONB)
    INTO v_m08_capsules
    FROM special_moments.time_capsules c
    JOIN account_platform.resources r ON r.id = c.id AND r.deleted_at IS NULL
    WHERE c.owner_id = v_actor;

    SELECT count(*)::BIGINT INTO v_m09_comments
    FROM couple_interaction.comments
    cm
    WHERE cm.author_id = v_actor AND cm.state = 'active';

    SELECT count(*)::BIGINT INTO v_active_grants
    FROM account_platform.resource_grants g
    JOIN account_platform.resources r ON r.id = g.resource_id AND r.owner_id = v_actor
    WHERE g.revoked_at IS NULL;

    SELECT count(*)::BIGINT INTO v_trash_count
    FROM account_platform.trashed_items t
    WHERE t.owner_id = v_actor AND t.state = 'trashed';

    v_dep_count := (v_m01_pub + v_m02_media + v_m05_events + v_m06_links + v_m07_exp + v_m07_set +
        v_m07_funds + jsonb_array_length(v_m08_capsules) + v_m09_comments + v_active_grants +
        v_trash_count)::INTEGER;

    v_job_id := gen_random_uuid();
    v_manifest := jsonb_build_object(
        'version', 2,
        'jobId', v_job_id,
        'scope', p_scope,
        'accountId', v_actor,
        'spaceId', v_space,
        'createdAt', clock_timestamp(),
        'excludesPlaintextSecrets', TRUE,
        'modules', jsonb_build_object(
        'M01_published', v_m01_pub,
        'M02_media', v_m02_media,
        'M05_events', v_m05_events,
        'M06_calendar_links', v_m06_links,
        'M07_confirmed_expenses', v_m07_exp,
        'M07_settlements', v_m07_set,
        'M07_funds', v_m07_funds,
        'M08_sealed_metadata', v_m08_capsules,
        'M09_comments', v_m09_comments,
        'M10_active_grants', v_active_grants,
        'M10_tombstones', v_trash_count
    ),
        'dependencyCount', v_dep_count
    );
    v_sha := encode(sha256(convert_to(v_manifest::TEXT, 'UTF8')), 'hex');

    INSERT INTO account_platform.backup_jobs(id, account_id, scope, status, result_ref, created_at,
        completed_at)
    VALUES (v_job_id, v_actor, p_scope, 'completed', v_sha, clock_timestamp(), clock_timestamp());

    INSERT INTO account_platform.backup_manifests(job_id, account_id, scope, space_id, manifest,
        manifest_sha256, dependency_count)
    VALUES (v_job_id, v_actor, p_scope, v_space, v_manifest, v_sha, v_dep_count);

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M10', 'backup.job.create', v_fingerprint, v_job_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', 'backup.job.create', v_job_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', v_job_id, 1, 'backup.job.created');

    RETURN v_job_id;
END;
$$;

CREATE FUNCTION app_internal.create_export_job(
    p_session_hash TEXT,
    p_command UUID,
    p_scope TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_space UUID := NULL;
    v_ids UUID[] := ARRAY[]::UUID[];
    v_job_id UUID;
    v_sha TEXT;
BEGIN
    IF p_command IS NULL OR p_scope NOT IN ('personal', 'shared') THEN
        RAISE EXCEPTION 'invalid export job' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = v_actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array('export.v2', p_scope)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M10' OR v_prior.action <> 'export.job.create'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN v_prior.result_ref;
    END IF;

    IF p_scope = 'shared' THEN
        SELECT s.id INTO v_space
        FROM account_platform.couple_spaces s
        JOIN account_platform.couple_memberships m ON m.space_id = s.id
            AND m.account_id = v_actor
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE s.state = 'active'
            OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > clock_timestamp())
        ORDER BY (s.state = 'active') DESC, s.created_at DESC, s.id DESC
        LIMIT 1;
        IF v_space IS NULL THEN
            RAISE EXCEPTION 'no eligible space for shared export' USING ERRCODE = '42501';
        END IF;
    END IF;

    SELECT COALESCE(array_agg(r.id ORDER BY r.id), ARRAY[]::UUID[])
    INTO v_ids
    FROM account_platform.resources r
    WHERE r.deleted_at IS NULL
        AND r.access_mode = 'standard'
        AND app_internal.can_read_resource(p_session_hash, r.id)
        AND (
        (p_scope = 'personal' AND r.owner_id = v_actor)
        OR (p_scope = 'shared' AND (
        (r.owner_id = v_actor AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        WHERE g.resource_id = r.id AND g.space_id = v_space AND g.revoked_at IS NULL
    ))
        OR (r.owner_id <> v_actor AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        WHERE g.resource_id = r.id AND g.space_id = v_space
        AND g.grantee_id = v_actor AND g.revoked_at IS NULL
    ))
    ))
    );

    v_job_id := gen_random_uuid();
    v_sha := encode(
        sha256(convert_to(jsonb_build_object('jobId', v_job_id, 'scope', p_scope, 'spaceId', v_space,
        'ids', v_ids)::TEXT, 'UTF8')),
        'hex'
    );

    INSERT INTO account_platform.export_jobs(id, account_id, scope, status, result_ref, created_at,
        completed_at)
    VALUES (v_job_id, v_actor, p_scope, 'completed', v_sha, clock_timestamp(), clock_timestamp());

    INSERT INTO account_platform.export_manifests(job_id, account_id, scope, space_id, resource_ids,
        manifest_sha256)
    VALUES (v_job_id, v_actor, p_scope, v_space, v_ids, v_sha);

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M10', 'export.job.create', v_fingerprint, v_job_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', 'export.job.create', v_job_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', v_job_id, 1, 'export.job.created');

    RETURN v_job_id;
END;
$$;

CREATE FUNCTION app_internal.create_restore_job(
    p_session_hash TEXT,
    p_command UUID,
    p_scope TEXT,
    p_source_job UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_prior app_internal.command_receipts%ROWTYPE;
    v_fingerprint TEXT;
    v_src_job account_platform.backup_jobs%ROWTYPE;
    v_manifest account_platform.backup_manifests%ROWTYPE;
    v_computed_sha TEXT;
    v_job_id UUID;
    v_status TEXT;
    v_completed_at TIMESTAMPTZ := NULL;
    v_integrity BOOLEAN := FALSE;
BEGIN
    IF p_command IS NULL OR p_source_job IS NULL OR p_scope NOT IN ('personal', 'shared',
        'full_system') THEN
        RAISE EXCEPTION 'invalid restore job' USING ERRCODE = '22023';
    END IF;
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = v_actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    v_fingerprint := encode(sha256(convert_to(jsonb_build_array('restore.v2', p_scope, p_source_job)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND THEN
        IF v_prior.module <> 'M10' OR v_prior.action <> 'restore.job.create'
            OR v_prior.request_hash <> v_fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN v_prior.result_ref;
    END IF;

    SELECT * INTO v_src_job FROM account_platform.backup_jobs
    WHERE id = p_source_job AND status = 'completed';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'source backup unavailable' USING ERRCODE = '23505';
    END IF;
    SELECT * INTO v_manifest FROM account_platform.backup_manifests
    WHERE job_id = p_source_job;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'source backup manifest missing' USING ERRCODE = '23505';
    END IF;
    IF v_src_job.scope = 'personal' THEN
        IF v_src_job.account_id <> v_actor THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        IF p_scope <> 'personal' THEN
            RAISE EXCEPTION 'restore scope mismatch' USING ERRCODE = '22023';
        END IF;
    ELSE
        IF p_scope <> v_src_job.scope THEN
            RAISE EXCEPTION 'restore scope mismatch' USING ERRCODE = '22023';
        END IF;
        IF v_src_job.account_id <> v_actor AND NOT EXISTS (
            SELECT 1 FROM account_platform.couple_memberships m
            JOIN account_platform.couple_spaces s ON s.id = m.space_id
            WHERE m.space_id = v_manifest.space_id AND m.account_id = v_actor
            AND s.state IN ('active', 'disconnecting', 'frozen')
        ) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;

    -- Verify manifest SHA-256 integrity (rejects tampered/corrupt backups).
    v_computed_sha := encode(sha256(convert_to(v_manifest.manifest::TEXT, 'UTF8')), 'hex');
    IF v_computed_sha <> v_manifest.manifest_sha256 OR v_src_job.result_ref <> v_manifest.manifest_sha256
        THEN
        RAISE EXCEPTION 'source backup manifest corrupted' USING ERRCODE = '23505';
    END IF;
    v_integrity := TRUE;

    -- D31: Personal restore verifies integrity safely without touching Partner data;
    --      Shared / full_system restore ALWAYS requires second-member approval (never unilateral!).
    IF p_scope = 'personal' THEN
        v_status := 'completed';
        v_completed_at := clock_timestamp();
    ELSE
        IF v_manifest.space_id IS NULL THEN
            RAISE EXCEPTION 'space required for dual-control restore'
                USING ERRCODE = '22023';
        END IF;
        v_status := 'pending_approval';
    END IF;

    v_job_id := gen_random_uuid();
    INSERT INTO account_platform.restore_jobs(
        id, account_id, scope, source_job_id, status, result_ref,
        created_at, completed_at, space_id, integrity_verified
    )
    VALUES (
        v_job_id, v_actor, p_scope, p_source_job, v_status, v_computed_sha,
        clock_timestamp(), v_completed_at, v_manifest.space_id, v_integrity
    );

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (v_actor, p_command, 'M10', 'restore.job.create', v_fingerprint, v_job_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', 'restore.job.create', v_job_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), v_actor, p_command, 'M10', v_job_id, 1, 'restore.job.created');

    RETURN v_job_id;
END;
$$;

CREATE FUNCTION app_internal.download_export_job(p_session_hash TEXT, p_job_id UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_job account_platform.export_jobs%ROWTYPE;
    v_manifest account_platform.export_manifests%ROWTYPE;
BEGIN
    IF v_actor IS NULL OR p_job_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO v_job FROM account_platform.export_jobs
    WHERE id = p_job_id AND account_id = v_actor AND status = 'completed';
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    SELECT * INTO v_manifest FROM account_platform.export_manifests
    WHERE job_id = p_job_id AND account_id = v_actor AND expires_at > clock_timestamp();
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    RETURN app_internal.build_live_export_bundle(p_session_hash, v_job, v_manifest);
END;
$$;

CREATE FUNCTION app_internal.export_my_account_section(p_session_hash TEXT)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    profile_data JSONB;
    preference_data JSONB;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    -- Explicit fields prevent future credential/internal columns entering exports.
    -- Avatar bytes/references belong to the separately authorized M02 adapter.
    SELECT jsonb_build_object('display_name', p.display_name, 'nickname', p.nickname,
        'birthday', to_char(p.birthday, 'YYYY-MM-DD'), 'bio', p.bio, 'version', p.version::TEXT)
    INTO profile_data FROM account_platform.profiles p WHERE p.user_id = actor;
    SELECT jsonb_build_object('theme', p.theme, 'language', p.language, 'timezone', p.timezone,
        'date_format', p.date_format, 'hour_cycle', p.hour_cycle, 'reduced_motion', p.reduced_motion,
        'font_scale', p.font_scale::TEXT, 'version', p.version::TEXT)
    INTO preference_data FROM account_platform.personal_preferences p
        WHERE p.user_id = actor;
    RETURN jsonb_build_object('schema_version', 1, 'section', 'm10.account_profile_preferences',
        'account_id', actor, 'profile', profile_data, 'personal_preferences', preference_data);
END;
$$;

CREATE FUNCTION app_internal.guard_account_export_artifact()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    RAISE EXCEPTION 'immutable export artifact' USING ERRCODE = '42501';
END;
$$;

CREATE FUNCTION app_internal.list_backup_jobs(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    scope TEXT,
    status TEXT,
    result_ref TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    completed_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT id, scope, status, result_ref, created_at, completed_at
    FROM account_platform.backup_jobs
    WHERE account_id = app_internal.session_actor(p_session_hash)
    ORDER BY created_at DESC;
$$;

CREATE FUNCTION app_internal.list_export_jobs(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    scope TEXT,
    status TEXT,
    result_ref TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    completed_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT id, scope, status, result_ref, created_at, completed_at
    FROM account_platform.export_jobs
    WHERE account_id = app_internal.session_actor(p_session_hash)
    ORDER BY created_at DESC;
$$;

CREATE FUNCTION app_internal.list_restore_jobs(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    scope TEXT,
    source_job_id UUID,
    status TEXT,
    result_ref TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    completed_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT r.id, r.scope, r.source_job_id, r.status, r.result_ref, r.created_at, r.completed_at
    FROM account_platform.restore_jobs r
    WHERE r.account_id = app_internal.session_actor(p_session_hash)
        OR (
        r.space_id IS NOT NULL
        AND r.scope IN ('shared', 'full_system')
        AND EXISTS (
        SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.couple_spaces s ON s.id = m.space_id
        WHERE m.space_id = r.space_id
        AND m.account_id = app_internal.session_actor(p_session_hash)
        AND s.state IN ('active', 'disconnecting', 'frozen')
    )
    )
    ORDER BY r.created_at DESC, r.id DESC;
$$;

CREATE FUNCTION app_internal.list_restore_jobs_detailed(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    scope TEXT,
    source_job_id UUID,
    status TEXT,
    result_ref TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    completed_at TIMESTAMP WITH TIME ZONE,
    requested_by UUID,
    space_id UUID,
    approved_by UUID,
    approved_at TIMESTAMP WITH TIME ZONE,
    integrity_verified BOOLEAN,
    can_approve BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH me AS (SELECT app_internal.session_actor(p_session_hash) AS actor)
    SELECT
    r.id, r.scope, r.source_job_id, r.status, r.result_ref, r.created_at, r.completed_at,
        r.account_id AS requested_by, r.space_id, r.approved_by, r.approved_at, r.integrity_verified,
        (
        r.status = 'pending_approval'
        AND r.space_id IS NOT NULL
        AND r.account_id <> me.actor
        AND EXISTS (
        SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.couple_spaces s ON s.id = m.space_id
        WHERE m.space_id = r.space_id AND m.account_id = me.actor
        AND s.state IN ('active', 'disconnecting', 'frozen')
    )
    ) AS can_approve
    FROM account_platform.restore_jobs r
    CROSS JOIN me
    WHERE me.actor IS NOT NULL
        AND (
        r.account_id = me.actor
        OR (
        r.space_id IS NOT NULL
        AND r.scope IN ('shared', 'full_system')
        AND EXISTS (
        SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.couple_spaces s ON s.id = m.space_id
        WHERE m.space_id = r.space_id AND m.account_id = me.actor
        AND s.state IN ('active', 'disconnecting', 'frozen')
    )
    )
    )
    ORDER BY r.created_at DESC, r.id DESC;
$$;

CREATE FUNCTION app_internal.purge_expired_account_export_artifacts(
    p_limit INTEGER DEFAULT 100
)
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    removed INTEGER;
BEGIN
    IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'invalid cleanup batch' USING ERRCODE = '22023';
    END IF;
    WITH candidates AS (
        SELECT id FROM account_platform.account_export_artifacts WHERE expires_at <=
        statement_timestamp()
        ORDER BY expires_at, id LIMIT p_limit FOR UPDATE SKIP LOCKED
    ), deleted AS (
        DELETE FROM account_platform.account_export_artifacts a USING candidates c
        WHERE a.id = c.id RETURNING a.id
    ) SELECT count(*) INTO removed FROM deleted;
    RETURN removed;
END;
$$;

CREATE FUNCTION app_internal.read_account_export_artifact(
    p_session_hash TEXT,
    p_artifact UUID
)
RETURNS TABLE(payload BYTEA, sha256 TEXT, expires_at TIMESTAMP WITH TIME ZONE)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT a.payload, a.sha256, a.expires_at FROM account_platform.account_export_artifacts a
    WHERE a.id = p_artifact AND a.account_id = app_internal.session_actor(p_session_hash)
        AND a.expires_at > clock_timestamp();
$$;
