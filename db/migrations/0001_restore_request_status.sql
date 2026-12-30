CREATE OR REPLACE FUNCTION app_internal.create_restore_job(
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
        -- Integrity verification only queues a request. No bytes have been restored.
        v_status := 'pending';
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
        clock_timestamp(), NULL, v_manifest.space_id, v_integrity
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

-- The baseline set completed_at on insertion, with the manifest digest as
-- result_ref. Those entries record validation, not a completed restore.
UPDATE account_platform.restore_jobs r
SET status = 'pending', completed_at = NULL
FROM account_platform.backup_manifests m
WHERE r.source_job_id = m.job_id AND r.result_ref = m.manifest_sha256
    AND r.scope = 'personal' AND r.status = 'completed' AND r.integrity_verified;
