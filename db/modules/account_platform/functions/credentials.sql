-- Account Platform / Credentials

CREATE FUNCTION app_internal.authorize_mfa_removal(
    p_token_hash TEXT,
    p_provider_token TEXT,
    p_enrollment_id UUID,
    p_expected_version BIGINT,
    p_receipt_hash TEXT
)
RETURNS TEXT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    claims JSONB;
    enrollment account_platform.mfa_enrollments%ROWTYPE;
    next_state TEXT;
BEGIN
    actor := app_internal.session_actor(p_token_hash);
    claims := app_internal.provider_claims(p_provider_token);
    IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::UUID
        OR claims->>'aal' IS DISTINCT FROM 'aal2' OR p_receipt_hash IS NULL
        OR p_receipt_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor FOR UPDATE;
    SELECT * INTO enrollment FROM account_platform.mfa_enrollments
    WHERE id = p_enrollment_id AND account_id = actor FOR UPDATE;
    IF NOT FOUND OR app_internal.session_actor(p_token_hash) IS DISTINCT
        FROM actor
        OR enrollment.state NOT IN ('pending', 'verified', 'enabled', 'cancelling', 'disabling')
        OR enrollment.provider_factor_id IS NULL
        OR enrollment.version IS DISTINCT FROM p_expected_version THEN
        RAISE EXCEPTION 'Enrollment transition denied' USING ERRCODE = '23514';
    END IF;
    next_state := CASE WHEN enrollment.state IN ('enabled', 'disabling') THEN 'disabling'
        ELSE 'cancelling' END;
    UPDATE account_platform.mfa_enrollments SET state = next_state, removal_receipt_hash =
        p_receipt_hash,
        recovery_receipt_hash = NULL WHERE id = enrollment.id;
    INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, 'mfa_removal_started', 'allowed', app_internal.security_event_summary(
        'mfa_removal_started'));
    RETURN next_state;
END;
$_$;

CREATE FUNCTION app_internal.begin_credential_change(p_token TEXT, p_id UUID, p_receipt TEXT)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    existing_id UUID;
BEGIN
    actor := (app_internal.provider_claims(p_token)->>'sub')::UUID;
    INSERT INTO account_platform.accounts(id, state) VALUES (actor, 'active') ON CONFLICT (id) DO
        NOTHING;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state IN ('active',
        'pending_verification') FOR UPDATE;
    IF NOT FOUND OR p_id IS NULL OR p_receipt IS NULL OR p_receipt !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'Credential change denied';
    END IF;
    UPDATE account_platform.accounts SET state = 'active' WHERE id = actor
        AND state = 'pending_verification';
    PERFORM app_internal.invalidate_credential_sessions(p_token, p_id);
    SELECT id INTO existing_id FROM account_platform.credential_changes
    WHERE account_id = actor AND completed_at IS NULL FOR UPDATE;
    IF FOUND THEN
        UPDATE account_platform.credential_changes SET receipt_hash = p_receipt
            WHERE id = existing_id;
        RETURN existing_id;
    END IF;
    INSERT INTO account_platform.credential_changes(id, account_id, receipt_hash)
        VALUES (p_id, actor, p_receipt);
    RETURN p_id;
END;
$_$;

CREATE FUNCTION app_internal.begin_mfa_enrollment(
    p_token_hash TEXT,
    p_provider_token TEXT,
    p_enrollment_id UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    claims JSONB;
    existing account_platform.mfa_enrollments%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_token_hash);
    claims := app_internal.provider_claims(p_provider_token);
    IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::UUID THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor FOR UPDATE;
    IF app_internal.session_actor(p_token_hash) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO existing FROM account_platform.mfa_enrollments
    WHERE account_id = actor AND state NOT IN ('cancelled', 'disabled');
    IF FOUND THEN
        IF existing.id = p_enrollment_id AND existing.state = 'pending' THEN
            RETURN existing.id;
        END IF;
        RAISE EXCEPTION 'Enrollment already in progress' USING ERRCODE = '23514';
    END IF;
    INSERT INTO account_platform.mfa_enrollments(id, account_id) VALUES (p_enrollment_id, actor);
    INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, 'mfa_setup_started', 'allowed', app_internal.security_event_summary(
        'mfa_setup_started'));
    RETURN p_enrollment_id;
END;
$$;

CREATE FUNCTION app_internal.bound_mfa_factor(p_token_hash TEXT, p_enrollment_id UUID)
RETURNS TABLE(provider_factor_id UUID, state TEXT, version BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.provider_factor_id, e.state, e.version FROM account_platform.mfa_enrollments e
    WHERE e.id = p_enrollment_id
        AND e.account_id = app_internal.session_actor(p_token_hash)
        AND e.state NOT IN ('cancelled', 'disabled');
$$;

CREATE FUNCTION app_internal.cancel_pending_mfa(
    p_token_hash TEXT,
    p_provider_token TEXT,
    p_enrollment_id UUID,
    p_expected_version BIGINT
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    claims JSONB;
    enrollment account_platform.mfa_enrollments%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_token_hash);
    claims := app_internal.provider_claims(p_provider_token);
    IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::UUID THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor FOR UPDATE;
    SELECT * INTO enrollment FROM account_platform.mfa_enrollments
    WHERE id = p_enrollment_id AND account_id = actor FOR UPDATE;
    IF app_internal.session_actor(p_token_hash) IS DISTINCT FROM actor
        OR NOT FOUND OR enrollment.state <> 'pending' OR enrollment.verified_at IS NOT NULL
        OR enrollment.version IS DISTINCT FROM p_expected_version THEN
        RAISE EXCEPTION 'Enrollment transition denied' USING ERRCODE = '23514';
    END IF;
    UPDATE account_platform.mfa_enrollments SET state = 'cancelling'
        WHERE id = enrollment.id;
    UPDATE account_platform.mfa_enrollments SET state = 'cancelled'
        WHERE id = enrollment.id;
    INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, 'mfa_cancelled', 'allowed', app_internal.security_event_summary('mfa_cancelled'));
END;
$$;

CREATE FUNCTION app_internal.consume_password_recovery(p_digest TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'app_internal'
AS $_$
DECLARE
    inserted INTEGER;
BEGIN
    IF p_digest IS NULL OR p_digest !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'Invalid recovery digest';
    END IF;
    INSERT INTO app_internal.password_recovery_consumptions(token_digest)
    VALUES (p_digest) ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS inserted = ROW_COUNT;
    RETURN inserted = 1;
END;
$_$;

CREATE FUNCTION app_internal.current_mfa_enrollment(p_token_hash TEXT)
RETURNS TABLE(
    id UUID,
    state TEXT,
    version BIGINT,
    created_at TIMESTAMP WITH TIME ZONE,
    verified_at TIMESTAMP WITH TIME ZONE,
    recovery_issued_at TIMESTAMP WITH TIME ZONE,
    recovery_acknowledged_at TIMESTAMP WITH TIME ZONE,
    enabled_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.id, e.state, e.version, e.created_at, e.verified_at,
        e.recovery_issued_at, e.recovery_acknowledged_at, e.enabled_at
    FROM account_platform.mfa_enrollments e
    WHERE e.account_id = app_internal.session_actor(p_token_hash)
        AND e.state NOT IN ('cancelled', 'disabled');
$$;

CREATE FUNCTION app_internal.finish_credential_change(p_token TEXT, p_id UUID, p_receipt TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    change account_platform.credential_changes%ROWTYPE;
BEGIN
    actor := (app_internal.provider_claims(p_token)->>'sub')::UUID;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Credential change denied';
    END IF;
    SELECT * INTO change FROM account_platform.credential_changes
    WHERE id = p_id AND account_id = actor FOR UPDATE;
    IF NOT FOUND OR change.completed_at IS NOT NULL OR p_receipt IS DISTINCT
        FROM change.receipt_hash THEN
        RAISE EXCEPTION 'Credential change denied';
    END IF;
    PERFORM app_internal.invalidate_credential_sessions(p_token, gen_random_uuid());
    UPDATE account_platform.credential_changes SET completed_at = clock_timestamp()
        WHERE id = p_id;
    INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, 'password_changed', 'allowed', app_internal.security_event_summary(
        'password_changed'));
    RETURN TRUE;
END;
$$;

CREATE FUNCTION app_internal.finish_mfa_removal(
    p_provider_token TEXT,
    p_enrollment_id UUID,
    p_receipt_hash TEXT
)
RETURNS TEXT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    claims JSONB;
    actor UUID;
    account_state TEXT;
    enrollment account_platform.mfa_enrollments%ROWTYPE;
    final_state TEXT;
    ev_type TEXT;
BEGIN
    claims := app_internal.provider_claims(p_provider_token);
    actor := (claims->>'sub')::UUID;
    SELECT state INTO account_state FROM account_platform.accounts
        WHERE id = actor FOR UPDATE;
    IF account_state IS DISTINCT FROM 'active' OR p_receipt_hash IS NULL THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO enrollment FROM account_platform.mfa_enrollments
    WHERE id = p_enrollment_id AND account_id = actor FOR UPDATE;
    IF NOT FOUND OR enrollment.state NOT IN ('cancelling', 'disabling')
        OR enrollment.removal_receipt_hash IS DISTINCT FROM p_receipt_hash THEN
        RAISE EXCEPTION 'Removal authorization denied' USING ERRCODE = '28000';
    END IF;
    final_state := CASE WHEN enrollment.state = 'disabling' THEN 'disabled'
        ELSE 'cancelled' END;
    UPDATE account_platform.mfa_enrollments
    SET state = final_state, removal_receipt_hash = NULL
    WHERE id = enrollment.id;
    ev_type := CASE WHEN final_state = 'disabled' THEN 'mfa_removed'
        ELSE 'mfa_cancelled' END;
    INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, ev_type, 'allowed', app_internal.security_event_summary(ev_type));
    RETURN final_state;
END;
$$;

CREATE FUNCTION app_internal.guard_mfa_enrollment()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.state <> 'pending' OR NEW.version <> 1 THEN
            RAISE EXCEPTION 'Invalid MFA enrollment transition' USING ERRCODE = '23514';
        END IF;
    ELSE
        IF NEW.id IS DISTINCT FROM OLD.id OR NEW.account_id IS DISTINCT
            FROM OLD.account_id
            OR NEW.created_at IS DISTINCT FROM OLD.created_at
            OR (OLD.provider_factor_id IS NOT NULL AND NEW.provider_factor_id IS DISTINCT
            FROM OLD.provider_factor_id)
            OR (OLD.verified_at IS NOT NULL AND NEW.verified_at IS DISTINCT
            FROM OLD.verified_at)
            OR (OLD.recovery_issued_at IS NOT NULL AND NEW.recovery_issued_at IS DISTINCT
            FROM OLD.recovery_issued_at)
            OR (OLD.recovery_acknowledged_at IS NOT NULL AND NEW.recovery_acknowledged_at IS
            DISTINCT FROM OLD.recovery_acknowledged_at)
            OR (OLD.enabled_at IS NOT NULL AND NEW.enabled_at IS DISTINCT
            FROM OLD.enabled_at)
            OR OLD.state IN ('cancelled', 'disabled')
            OR NOT (NEW.state = OLD.state
            OR (OLD.state = 'pending' AND NEW.state IN ('verified', 'cancelling'))
            OR (OLD.state = 'verified' AND NEW.state IN ('enabled', 'cancelling'))
            OR (OLD.state = 'enabled' AND NEW.state = 'disabling')
            OR (OLD.state = 'cancelling' AND NEW.state = 'cancelled')
            OR (OLD.state = 'disabling' AND NEW.state = 'disabled')) THEN
            RAISE EXCEPTION 'Invalid MFA enrollment transition' USING ERRCODE = '23514';
        END IF;
        NEW.version := OLD.version + 1;
        NEW.updated_at := GREATEST(OLD.updated_at, clock_timestamp());
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.invalidate_credential_sessions(p_token TEXT, p_event UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    claims JSONB;
    actor UUID;
    cutoff BIGINT;
BEGIN
    claims := app_internal.provider_claims(p_token);
    actor := (claims->>'sub')::UUID;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND OR p_event IS NULL THEN
        RAISE EXCEPTION 'Credential operation denied';
    END IF;
    IF EXISTS (SELECT 1 FROM account_platform.mfa_enrollments WHERE account_id = actor
        AND verified_at IS NOT NULL AND state NOT IN ('cancelled', 'disabled'))
        AND claims->>'aal' IS DISTINCT FROM 'aal2' THEN
        RAISE EXCEPTION 'Credential operation denied';
    END IF;
    IF EXISTS (SELECT 1 FROM account_platform.credential_security_events
        WHERE id = p_event AND account_id = actor) THEN
        RETURN FALSE;
    END IF;
    cutoff := floor(extract(epoch FROM clock_timestamp()))::BIGINT;
    INSERT INTO account_platform.credential_security_events(id, account_id, invalid_before)
        VALUES (p_event, actor, cutoff);
    UPDATE account_platform.accounts SET credentials_invalid_before = GREATEST(COALESCE(
        credentials_invalid_before, cutoff), cutoff),
        security_version = security_version + 1 WHERE id = actor;
    WITH changed AS (
        UPDATE account_platform.sessions SET revoked_at = GREATEST(created_at, clock_timestamp())
        WHERE account_id = actor AND revoked_at IS NULL RETURNING id, revoked_at
    ) INSERT INTO account_platform.session_revocations(session_id, actor_id, revoked_at, reason)
    SELECT id, actor, revoked_at, 'credentials_invalidated' FROM changed;
    RETURN TRUE;
END;
$$;

CREATE FUNCTION app_internal.invalidate_mfa_sessions()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    WITH changed AS (
        UPDATE account_platform.sessions SET revoked_at = GREATEST(created_at, clock_timestamp())
        WHERE account_id = NEW.account_id AND revoked_at IS NULL
        RETURNING id, account_id, revoked_at
    ) INSERT INTO account_platform.session_revocations(session_id, actor_id, revoked_at, reason)
    SELECT id, account_id, revoked_at, 'mfa_changed' FROM changed;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.lock_mfa_account()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    UPDATE account_platform.accounts SET security_version = security_version + 1
    WHERE id = NEW.account_id;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.pending_credential_change(
    p_token TEXT,
    p_id UUID,
    p_receipt TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    claims JSONB;
    actor UUID;
    change_id UUID;
BEGIN
    claims := app_internal.provider_claims(p_token);
    actor := (claims->>'sub')::UUID;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Credential change denied';
    END IF;
    IF EXISTS (SELECT 1 FROM account_platform.mfa_enrollments WHERE account_id = actor
        AND verified_at IS NOT NULL AND state NOT IN ('cancelled', 'disabled'))
        AND claims->>'aal' IS DISTINCT FROM 'aal2' THEN
        RAISE EXCEPTION 'Credential change denied';
    END IF;
    SELECT id INTO change_id FROM account_platform.credential_changes
    WHERE id = p_id AND account_id = actor AND receipt_hash = p_receipt
        AND completed_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Credential change denied';
    END IF;
    RETURN change_id;
END;
$$;

CREATE FUNCTION app_internal.pending_mfa_removal(
    p_provider_token TEXT,
    p_enrollment_id UUID,
    p_receipt_hash TEXT
)
RETURNS TABLE(provider_factor_id UUID, state TEXT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    claims JSONB;
    actor UUID;
    account_state TEXT;
BEGIN
    claims := app_internal.provider_claims(p_provider_token);
    actor := (claims->>'sub')::UUID;
    SELECT a.state INTO account_state FROM account_platform.accounts a
        WHERE a.id = actor FOR UPDATE;
    IF account_state IS DISTINCT FROM 'active' OR p_receipt_hash IS NULL THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    RETURN QUERY SELECT e.provider_factor_id, e.state FROM account_platform.mfa_enrollments e
    WHERE e.id = p_enrollment_id AND e.account_id = actor
        AND e.state IN ('cancelling', 'disabling') AND e.removal_receipt_hash = p_receipt_hash
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Removal authorization denied' USING ERRCODE = '28000';
    END IF;
END;
$$;

CREATE FUNCTION app_internal.record_mfa_factor(
    p_token_hash TEXT,
    p_provider_token TEXT,
    p_enrollment_id UUID,
    p_expected_version BIGINT,
    p_factor_id UUID,
    p_verified BOOLEAN
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    claims JSONB;
    enrollment account_platform.mfa_enrollments%ROWTYPE;
    result_version BIGINT;
BEGIN
    actor := app_internal.session_actor(p_token_hash);
    claims := app_internal.provider_claims(p_provider_token);
    IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::UUID
        OR p_factor_id IS NULL OR p_verified IS NULL
        OR (p_verified AND claims->>'aal' IS DISTINCT FROM 'aal2') THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor FOR UPDATE;
    IF app_internal.session_actor(p_token_hash) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO enrollment FROM account_platform.mfa_enrollments
    WHERE id = p_enrollment_id AND account_id = actor FOR UPDATE;
    IF NOT FOUND OR enrollment.state <> 'pending'
        OR enrollment.version IS DISTINCT FROM p_expected_version
        OR (enrollment.provider_factor_id IS NOT NULL AND enrollment.provider_factor_id <>
        p_factor_id)
        OR (p_verified AND enrollment.provider_factor_id IS NULL) THEN
        RAISE EXCEPTION 'Enrollment transition denied' USING ERRCODE = '23514';
    END IF;
    IF NOT p_verified AND enrollment.provider_factor_id = p_factor_id THEN
        RETURN enrollment.version;
    END IF;
    UPDATE account_platform.mfa_enrollments SET provider_factor_id = p_factor_id,
        state = CASE WHEN p_verified THEN 'verified' ELSE 'pending' END,
        verified_at = CASE WHEN p_verified THEN clock_timestamp() ELSE NULL END
    WHERE id = enrollment.id RETURNING version INTO result_version;
    IF p_verified THEN
        INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
        VALUES (actor, 'mfa_verified', 'allowed', app_internal.security_event_summary('mfa_verified'));
    END IF;
    RETURN result_version;
END;
$$;

CREATE FUNCTION app_internal.record_mfa_recovery(
    p_token_hash TEXT,
    p_provider_token TEXT,
    p_enrollment_id UUID,
    p_expected_version BIGINT,
    p_receipt_hash TEXT,
    p_acknowledge BOOLEAN
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    claims JSONB;
    enrollment account_platform.mfa_enrollments%ROWTYPE;
    result_version BIGINT;
    ev_type TEXT;
BEGIN
    actor := app_internal.session_actor(p_token_hash);
    claims := app_internal.provider_claims(p_provider_token);
    IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::UUID
        OR claims->>'aal' IS DISTINCT FROM 'aal2' OR p_acknowledge IS NULL
        OR p_receipt_hash IS NULL OR p_receipt_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor FOR UPDATE;
    IF app_internal.session_actor(p_token_hash) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO enrollment FROM account_platform.mfa_enrollments
    WHERE id = p_enrollment_id AND account_id = actor FOR UPDATE;
    IF NOT FOUND OR enrollment.state <> 'verified'
        OR enrollment.version IS DISTINCT FROM p_expected_version THEN
        RAISE EXCEPTION 'Enrollment transition denied' USING ERRCODE = '23514';
    END IF;
    IF p_acknowledge THEN
        IF enrollment.recovery_issued_at IS NULL
            OR enrollment.recovery_receipt_hash IS DISTINCT FROM p_receipt_hash THEN
            RAISE EXCEPTION 'Recovery acknowledgment denied' USING ERRCODE = '23514';
        END IF;
        UPDATE account_platform.mfa_enrollments SET recovery_acknowledged_at = clock_timestamp(),
            enabled_at = clock_timestamp(), state = 'enabled', recovery_receipt_hash = NULL
        WHERE id = enrollment.id RETURNING version INTO result_version;
        ev_type := 'mfa_enabled';
    ELSE
        IF enrollment.recovery_issued_at IS NOT NULL THEN
            IF enrollment.recovery_receipt_hash = p_receipt_hash THEN
                RETURN enrollment.version;
            END IF;
            RAISE EXCEPTION 'Recovery already issued' USING ERRCODE = '23514';
        END IF;
        UPDATE account_platform.mfa_enrollments SET recovery_issued_at = clock_timestamp(),
            recovery_receipt_hash = p_receipt_hash
        WHERE id = enrollment.id RETURNING version INTO result_version;
        ev_type := 'mfa_recovery_issued';
    END IF;
    INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, ev_type, 'allowed', app_internal.security_event_summary(ev_type));
    RETURN result_version;
END;
$_$;

CREATE FUNCTION app_internal.replace_mfa_recovery_receipt(
    p_token_hash TEXT,
    p_provider_token TEXT,
    p_enrollment_id UUID,
    p_expected_version BIGINT,
    p_receipt_hash TEXT
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    claims JSONB;
    enrollment account_platform.mfa_enrollments%ROWTYPE;
    result_version BIGINT;
BEGIN
    actor := app_internal.session_actor(p_token_hash);
    claims := app_internal.provider_claims(p_provider_token);
    IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::UUID
        OR claims->>'aal' IS DISTINCT FROM 'aal2'
        OR p_receipt_hash IS NULL OR p_receipt_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor FOR UPDATE;
    IF app_internal.session_actor(p_token_hash) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO enrollment FROM account_platform.mfa_enrollments
    WHERE id = p_enrollment_id AND account_id = actor FOR UPDATE;
    IF NOT FOUND OR enrollment.state <> 'verified'
        OR enrollment.version IS DISTINCT FROM p_expected_version THEN
        RAISE EXCEPTION 'Enrollment transition denied' USING ERRCODE = '23514';
    END IF;
    IF enrollment.recovery_receipt_hash = p_receipt_hash THEN
        RETURN enrollment.version;
    END IF;
    UPDATE account_platform.mfa_enrollments SET recovery_receipt_hash = p_receipt_hash,
        recovery_issued_at = COALESCE(recovery_issued_at, clock_timestamp())
    WHERE id = enrollment.id RETURNING version INTO result_version;
    INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, 'mfa_recovery_replaced', 'allowed', app_internal.security_event_summary(
        'mfa_recovery_replaced'));
    RETURN result_version;
END;
$_$;
