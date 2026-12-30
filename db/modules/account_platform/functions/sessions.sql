-- Account Platform / Sessions

CREATE FUNCTION app_internal.authenticate_session(p_token_hash TEXT)
RETURNS UUID
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    UPDATE account_platform.sessions s SET last_seen = GREATEST(s.last_seen, clock_timestamp())
    FROM account_platform.accounts a
    WHERE s.account_id = a.id AND a.state = 'active'
        AND s.token_hash = p_token_hash AND s.revoked_at IS NULL
        AND s.created_at <= statement_timestamp() AND s.expires_at > statement_timestamp()
    RETURNING s.account_id;
$$;

CREATE FUNCTION app_internal.check_auth_rate_limit(p_action TEXT, p_subject_hash TEXT)
RETURNS TABLE(allowed BOOLEAN, retry_after INTEGER)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_policy app_internal.auth_rate_policies%ROWTYPE;
    v_bucket app_internal.auth_rate_buckets%ROWTYPE;
    v_now TIMESTAMPTZ := clock_timestamp();
    v_elapsed NUMERIC;
BEGIN
    IF p_action IS NULL OR p_subject_hash IS NULL OR p_subject_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid rate limit input' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_policy FROM app_internal.auth_rate_policies WHERE action = p_action;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'invalid rate limit action' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_bucket FROM app_internal.auth_rate_buckets
    WHERE action = p_action AND subject_hash = p_subject_hash;
    IF NOT FOUND THEN
        RETURN QUERY SELECT TRUE, 0;
        RETURN;
    END IF;
    v_elapsed := extract(epoch FROM (v_now - v_bucket.window_start));
    IF v_elapsed >= v_policy.window_seconds OR v_bucket.count < v_policy.max_requests THEN
        RETURN QUERY SELECT TRUE, 0;
        RETURN;
    END IF;
    RETURN QUERY SELECT FALSE, GREATEST(1, ceil(v_policy.window_seconds - v_elapsed)::INTEGER);
END;
$_$;

CREATE FUNCTION app_internal.consume_auth_rate_limit(p_action TEXT, p_subject_hash TEXT)
RETURNS TABLE(allowed BOOLEAN, retry_after INTEGER, just_blocked BOOLEAN)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    v_policy app_internal.auth_rate_policies%ROWTYPE;
    v_bucket app_internal.auth_rate_buckets%ROWTYPE;
    v_now TIMESTAMPTZ := clock_timestamp();
    v_elapsed NUMERIC;
BEGIN
    IF p_action IS NULL OR p_subject_hash IS NULL OR p_subject_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid rate limit input' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_policy FROM app_internal.auth_rate_policies WHERE action = p_action;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'invalid rate limit action' USING ERRCODE = '22023';
    END IF;

    -- Opportunistic bounded TTL cleanup of stale rate-limit buckets.
    DELETE FROM app_internal.auth_rate_buckets
    WHERE ctid IN (
        SELECT ctid FROM app_internal.auth_rate_buckets
        WHERE window_start < v_now - INTERVAL '2 days'
        LIMIT 100
    );

    INSERT INTO app_internal.auth_rate_buckets(action, subject_hash, window_start, count, notified)
    VALUES (p_action, p_subject_hash, v_now, 0, FALSE)
    ON CONFLICT (action, subject_hash) DO NOTHING;

    SELECT * INTO STRICT v_bucket FROM app_internal.auth_rate_buckets
    WHERE action = p_action AND subject_hash = p_subject_hash
    FOR UPDATE;

    v_elapsed := extract(epoch FROM (v_now - v_bucket.window_start));
    IF v_elapsed >= v_policy.window_seconds THEN
        UPDATE app_internal.auth_rate_buckets
        SET window_start = v_now, count = 1, notified = FALSE
        WHERE action = p_action AND subject_hash = p_subject_hash;
        RETURN QUERY SELECT TRUE, 0, FALSE;
        RETURN;
    END IF;

    IF v_bucket.count >= v_policy.max_requests THEN
        IF NOT v_bucket.notified THEN
            UPDATE app_internal.auth_rate_buckets
            SET notified = TRUE
            WHERE action = p_action AND subject_hash = p_subject_hash;
            RETURN QUERY SELECT FALSE, GREATEST(1, ceil(v_policy.window_seconds - v_elapsed)::INTEGER),
                TRUE;
        ELSE
            RETURN QUERY SELECT FALSE, GREATEST(1, ceil(v_policy.window_seconds - v_elapsed)::INTEGER),
                FALSE;
        END IF;
        RETURN;
    END IF;

    UPDATE app_internal.auth_rate_buckets
    SET count = count + 1
    WHERE action = p_action AND subject_hash = p_subject_hash;
    RETURN QUERY SELECT TRUE, 0, FALSE;
END;
$_$;

CREATE FUNCTION app_internal.invalidate_inactive_account_sessions()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    WITH changed AS (
        UPDATE account_platform.sessions SET revoked_at = GREATEST(created_at, clock_timestamp())
        WHERE account_id = NEW.id AND revoked_at IS NULL
        RETURNING id, account_id, revoked_at
    ) INSERT INTO account_platform.session_revocations(session_id, actor_id, revoked_at, reason)
    SELECT id, account_id, revoked_at, 'account_inactive' FROM changed;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.issue_verified_session(
    p_provider_token TEXT,
    p_display_name TEXT,
    p_session_id UUID,
    p_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    account_state TEXT;
    claims JSONB;
    p_account_id UUID;
    p_expires_at TIMESTAMPTZ;
BEGIN
    claims := app_internal.provider_claims(p_provider_token);
    p_account_id := (claims->>'sub')::UUID;
    p_expires_at := to_timestamp((claims->>'exp')::DOUBLE PRECISION);
    IF p_expires_at IS NULL OR p_expires_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Session issuance denied';
    END IF;
    INSERT INTO account_platform.accounts(id, state) VALUES (p_account_id, 'active')
    ON CONFLICT (id) DO NOTHING;
    SELECT state INTO account_state FROM account_platform.accounts
    WHERE id = p_account_id FOR UPDATE;
    IF EXISTS (SELECT 1 FROM account_platform.accounts WHERE id = p_account_id
        AND credentials_invalid_before IS NOT NULL
        AND (claims->>'iat')::NUMERIC <= credentials_invalid_before) THEN
        RAISE EXCEPTION 'Session issuance denied' USING ERRCODE = '28000';
    END IF;
    IF EXISTS (SELECT 1 FROM account_platform.credential_changes WHERE account_id = p_account_id
        AND completed_at IS NULL) THEN
        RAISE EXCEPTION 'Session issuance denied' USING ERRCODE = '28000';
    END IF;
    IF account_state = 'pending_verification' THEN
        UPDATE account_platform.accounts SET state = 'active' WHERE id = p_account_id;
    ELSIF account_state IS DISTINCT FROM 'active' THEN
        RAISE EXCEPTION 'Session issuance denied';
    END IF;
    IF EXISTS (SELECT 1 FROM account_platform.mfa_enrollments
        WHERE account_id = p_account_id AND verified_at IS NOT NULL
        AND state NOT IN ('cancelled', 'disabled'))
        AND claims->>'aal' IS DISTINCT FROM 'aal2' THEN
        RAISE EXCEPTION 'Session issuance denied' USING ERRCODE = '28000';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM account_platform.profiles WHERE user_id = p_account_id) THEN
        INSERT INTO account_platform.profiles(user_id, display_name)
        VALUES (p_account_id, btrim(p_display_name));
    END IF;
    INSERT INTO account_platform.sessions(id, account_id, token_hash, expires_at)
    VALUES (p_session_id, p_account_id, p_token_hash, p_expires_at);
    INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (p_account_id, 'login_succeeded', 'allowed', app_internal.security_event_summary(
        'login_succeeded'));
    RETURN p_session_id;
END;
$$;

CREATE FUNCTION app_internal.session_actor(p_token_hash TEXT)
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.account_id
    FROM account_platform.sessions s JOIN account_platform.accounts a ON a.id = s.account_id
    WHERE s.token_hash = p_token_hash AND s.revoked_at IS NULL
        AND s.created_at <= statement_timestamp()
        AND s.expires_at > statement_timestamp() AND a.state = 'active';
$$;

CREATE FUNCTION app_internal.provider_claims(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    parts TEXT[];
    header JSONB;
    claims JSONB;
    expected TEXT;
    verifier app_internal.auth_verifier%ROWTYPE;
    now_epoch NUMERIC := extract(epoch FROM clock_timestamp());
BEGIN
    IF p_token IS NULL OR length(p_token) > 16384
        OR p_token !~ '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{43}$' THEN
        RAISE EXCEPTION 'Authentication denied';
    END IF;
    parts := string_to_array(p_token, '.');
    header := convert_from(decode(translate(parts[1], '-_', '+/') || repeat('=', (4-length(parts[1])
        %4)%4), 'base64'), 'UTF8')::JSONB;
    IF header->>'alg' IS DISTINCT FROM 'HS256' OR header ? 'crit' THEN
        RAISE EXCEPTION 'Authentication denied';
    END IF;
    SELECT * INTO STRICT verifier FROM app_internal.auth_verifier WHERE singleton;
    expected := rtrim(translate(encode(app_internal.hmac(parts[1] || '.' || parts[2], verifier.signing_key,
        'sha256'), 'base64'), '+/', '-_'), '=');
    IF expected IS DISTINCT FROM parts[3] THEN
        RAISE EXCEPTION 'Authentication denied';
    END IF;
    claims := convert_from(decode(translate(parts[2], '-_', '+/') || repeat('=', (4-length(parts[2])
        %4)%4), 'base64'), 'UTF8')::JSONB;
    IF claims->>'iss' IS DISTINCT FROM verifier.issuer
        OR claims->>'aud' IS DISTINCT FROM 'authenticated'
        OR claims->>'role' IS DISTINCT FROM 'authenticated'
        OR claims->>'is_anonymous' IS DISTINCT FROM 'false'
        OR jsonb_typeof(claims->'exp') IS DISTINCT FROM 'number'
        OR jsonb_typeof(claims->'iat') IS DISTINCT FROM 'number'
        OR (claims->>'exp')::NUMERIC <= now_epoch
        OR (claims->>'iat')::NUMERIC > now_epoch
        OR ((claims ? 'nbf') AND (claims->>'nbf')::NUMERIC > now_epoch)
        OR NULLIF(claims->>'email', '') IS NULL
        OR (claims->>'sub') IS NULL THEN
        RAISE EXCEPTION 'Authentication denied';
    END IF;
    PERFORM (claims->>'sub')::UUID;
    RETURN claims;
EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
    END;
$_$;

CREATE FUNCTION app_internal.reset_auth_rate_limit(p_action TEXT, p_subject_hash TEXT)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
BEGIN
    IF p_action IS NULL OR p_subject_hash IS NULL OR p_subject_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid rate limit input' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM app_internal.auth_rate_policies WHERE action = p_action) THEN
        RAISE EXCEPTION 'invalid rate limit action' USING ERRCODE = '22023';
    END IF;
    DELETE FROM app_internal.auth_rate_buckets
    WHERE action = p_action AND subject_hash = p_subject_hash;
END;
$_$;

CREATE FUNCTION app_internal.list_my_security_activity(
    p_session_hash TEXT,
    p_limit INTEGER DEFAULT 50
)
RETURNS TABLE(
    id UUID,
    source TEXT,
    event_type TEXT,
    outcome TEXT,
    summary TEXT,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH caller AS (
        SELECT app_internal.session_actor(p_session_hash) AS actor
    )
    SELECT * FROM (
        SELECT
        e.id,
        'security'::TEXT AS source,
        e.event_type,
        e.outcome,
        e.summary,
        e.created_at
        FROM account_platform.security_events e
        CROSS JOIN caller c
        WHERE c.actor IS NOT NULL AND e.account_id = c.actor

        UNION ALL

        SELECT
        a.event_id AS id,
        'audit'::TEXT AS source,
        a.action AS event_type,
        'allowed'::TEXT AS outcome,
        CASE a.action
        WHEN 'pairing.invite' THEN 'Tạo lời mời ghép đôi'
        WHEN 'pairing.accept' THEN 'Chấp nhận lời mời ghép đôi'
        WHEN 'pairing.reject' THEN 'Từ chối lời mời ghép đôi'
        WHEN 'pairing.revoke' THEN 'Thu hồi lời mời ghép đôi'
        WHEN 'pairing.confirm' THEN 'Xác nhận ghép đôi'
        WHEN 'space.disconnect' THEN 'Ngừng liên kết Space'
        WHEN 'space.finalize' THEN 'Đóng Space sau thời hạn 30 ngày'
        WHEN 'credential.change' THEN 'Hoàn tất thay đổi mật khẩu'
        WHEN 'mfa.enable' THEN 'Bật xác thực hai bước'
        WHEN 'mfa.remove' THEN 'Gỡ xác thực hai bước'
        WHEN 'permission.grant' THEN 'Cấp quyền chia sẻ nội dung'
        WHEN 'permission.revoke' THEN 'Thu hồi quyền chia sẻ nội dung'
        WHEN 'trash.restore' THEN 'Khôi phục mục từ thùng rác'
        WHEN 'trash.purge' THEN 'Xóa vĩnh viễn mục trong thùng rác'
        ELSE 'Hoạt động tài khoản (' || LEFT(regexp_replace(a.action, '[^a-zA-Z0-9._-]', '', 'g'),
        48) || ')'
        END AS summary,
        a.recorded_at AS created_at
        FROM app_internal.audit_events a
        CROSS JOIN caller c
        WHERE c.actor IS NOT NULL
        AND a.actor_id = c.actor
        AND a.module = 'M10'
    ) combined
    ORDER BY created_at DESC, id DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100);
$$;

CREATE FUNCTION app_internal.list_sessions(p_token_hash TEXT)
RETURNS TABLE(
    id UUID,
    created_at TIMESTAMP WITH TIME ZONE,
    expires_at TIMESTAMP WITH TIME ZONE,
    revoked_at TIMESTAMP WITH TIME ZONE,
    is_current BOOLEAN,
    last_seen TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.id, s.created_at, s.expires_at, s.revoked_at, s.token_hash = p_token_hash, s.last_seen
    FROM account_platform.sessions s WHERE s.account_id = app_internal.session_actor(p_token_hash)
    ORDER BY s.created_at DESC, s.id;
$$;

CREATE FUNCTION app_internal.revoke_other_sessions(p_token_hash TEXT)
RETURNS INTEGER
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH changed AS (
        UPDATE account_platform.sessions SET revoked_at = statement_timestamp()
        WHERE account_id = app_internal.session_actor(p_token_hash)
        AND token_hash <> p_token_hash AND revoked_at IS NULL
        AND created_at <= statement_timestamp() AND expires_at > statement_timestamp()
        RETURNING id, account_id, revoked_at
    ), recorded AS (
        INSERT INTO account_platform.session_revocations(session_id, actor_id, revoked_at, reason)
        SELECT id, account_id, revoked_at, 'user_revoked' FROM changed
        RETURNING session_id, actor_id
    ), logged AS (
        INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
        SELECT actor_id, 'other_sessions_revoked', 'allowed', app_internal.security_event_summary(
        'other_sessions_revoked')
        FROM (SELECT DISTINCT actor_id FROM recorded) d
        RETURNING id
    )
    SELECT count(*)::INTEGER FROM recorded;
$$;

CREATE FUNCTION app_internal.revoke_session(p_token_hash TEXT, p_session_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH changed AS (
        UPDATE account_platform.sessions SET revoked_at = statement_timestamp()
        WHERE id = p_session_id
        AND account_id = app_internal.session_actor(p_token_hash)
        AND revoked_at IS NULL
        RETURNING id, account_id, revoked_at
    ), recorded AS (
        INSERT INTO account_platform.session_revocations(session_id, actor_id, revoked_at, reason)
        SELECT id, account_id, revoked_at, 'user_revoked' FROM changed
        RETURNING session_id, actor_id
    ), logged AS (
        INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
        SELECT actor_id, 'session_revoked', 'allowed', app_internal.security_event_summary(
        'session_revoked')
        FROM recorded
        RETURNING id
    )
    SELECT EXISTS (SELECT 1 FROM recorded);
$$;
