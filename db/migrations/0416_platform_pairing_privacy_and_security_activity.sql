-- Stage 13.03: Pairing/Space name privacy masking, server-side auth rate
-- limiting (hashed subject keys only), and redacted ST-24 Security Activity.
-- Covers T05 (OS-HJ4YMX), T06 (OS-K5FBQX), and REV-0107.

-- ============================================================================
-- 1. Pairing & Space name privacy masking after termination/expiry/closure
-- ============================================================================

CREATE OR REPLACE FUNCTION app_internal.inspect_pairing_invitation(
  p_session_hash text,
  p_id uuid,
  p_invite_hash text DEFAULT NULL
)
RETURNS TABLE(
  id uuid,
  state text,
  expires_at timestamptz,
  version bigint,
  creator_id uuid,
  creator_name text,
  recipient_id uuid,
  recipient_name text,
  space_id uuid
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
  SELECT
    i.id,
    CASE
      WHEN i.state IN ('pending', 'awaiting_confirmation') AND i.expires_at <= statement_timestamp()
        THEN 'expired'
      ELSE i.state
    END,
    i.expires_at,
    i.version,
    i.creator_id,
    CASE
      WHEN creator.state = 'active'
        AND NOT (i.state IN ('revoked', 'rejected', 'expired')
          OR (i.state IN ('pending', 'awaiting_confirmation') AND i.expires_at <= statement_timestamp()))
        AND (s.id IS NULL OR s.state NOT IN ('closed', 'archived'))
        THEN cp.display_name
      ELSE NULL
    END,
    i.accepted_by,
    CASE
      WHEN recipient.state = 'active'
        AND NOT (i.state IN ('revoked', 'rejected', 'expired')
          OR (i.state IN ('pending', 'awaiting_confirmation') AND i.expires_at <= statement_timestamp()))
        AND (s.id IS NULL OR s.state NOT IN ('closed', 'archived'))
        THEN rp.display_name
      ELSE NULL
    END,
    s.id
  FROM account_platform.pairing_invitations i
  JOIN account_platform.accounts creator ON creator.id = i.creator_id
  LEFT JOIN account_platform.profiles cp ON cp.user_id = i.creator_id
  LEFT JOIN account_platform.accounts recipient ON recipient.id = i.accepted_by
  LEFT JOIN account_platform.profiles rp ON rp.user_id = i.accepted_by
  LEFT JOIN account_platform.couple_spaces s ON s.invitation_id = i.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  WHERE i.id = p_id AND caller.actor IS NOT NULL AND (
    caller.actor IN (i.creator_id, i.accepted_by)
    OR (
      i.state = 'pending'
      AND i.expires_at > statement_timestamp()
      AND creator.state = 'active'
      AND i.token_hash = p_invite_hash
    )
  );
$function$;
REVOKE ALL ON FUNCTION app_internal.inspect_pairing_invitation(text, uuid, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.list_my_spaces(p_session_hash text)
RETURNS TABLE(
  id uuid,
  state text,
  version bigint,
  created_at timestamptz,
  partner_id uuid,
  partner_name text,
  disconnected_at timestamptz,
  processing_until timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
  SELECT
    s.id,
    s.state,
    s.version,
    s.created_at,
    partner.account_id,
    CASE
      WHEN account.state = 'active' AND s.state NOT IN ('closed', 'archived')
        THEN profile.display_name
      ELSE NULL
    END,
    d.initiated_at,
    d.processing_until
  FROM account_platform.couple_memberships own
  JOIN account_platform.couple_spaces s ON s.id = own.space_id
  JOIN account_platform.couple_memberships partner
    ON partner.space_id = s.id AND partner.account_id <> own.account_id
  JOIN account_platform.accounts account ON account.id = partner.account_id
  LEFT JOIN account_platform.profiles profile ON profile.user_id = partner.account_id
  LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
  WHERE own.account_id = app_internal.session_actor(p_session_hash)
  ORDER BY s.created_at DESC, s.id
  LIMIT 100;
$function$;
REVOKE ALL ON FUNCTION app_internal.list_my_spaces(text) FROM PUBLIC;

-- ============================================================================
-- 2. Auth rate limiting (hashed subject keys only; never raw email/IP/secret)
-- ============================================================================

CREATE TABLE app_internal.auth_rate_policies (
  action text PRIMARY KEY CHECK (
    action IN (
      'login_fail',
      'signup',
      'password_recovery',
      'password_prepare',
      'password_complete',
      'mfa_fail',
      'mfa_reauth',
      'mfa_resume_removal',
      'auth_ip',
      'security_activity_list'
    )
  ),
  max_requests integer NOT NULL CHECK (max_requests BETWEEN 1 AND 1000),
  window_seconds integer NOT NULL CHECK (window_seconds BETWEEN 1 AND 86400)
);
ALTER TABLE app_internal.auth_rate_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_internal.auth_rate_policies FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE app_internal.auth_rate_policies FROM PUBLIC;

INSERT INTO app_internal.auth_rate_policies(action, max_requests, window_seconds) VALUES
  ('login_fail', 10, 900),
  ('signup', 10, 900),
  ('password_recovery', 5, 900),
  ('password_prepare', 10, 900),
  ('password_complete', 10, 900),
  ('mfa_fail', 10, 900),
  ('mfa_reauth', 10, 900),
  ('mfa_resume_removal', 10, 900),
  ('auth_ip', 500, 900),
  ('security_activity_list', 60, 60)
ON CONFLICT (action) DO NOTHING;

CREATE TABLE app_internal.auth_rate_buckets (
  action text NOT NULL REFERENCES app_internal.auth_rate_policies(action),
  subject_hash text NOT NULL CHECK (subject_hash ~ '^[0-9a-f]{64}$'),
  window_start timestamptz NOT NULL,
  count integer NOT NULL CHECK (count >= 0),
  notified boolean NOT NULL DEFAULT false,
  PRIMARY KEY (action, subject_hash)
);
CREATE INDEX auth_rate_buckets_by_window ON app_internal.auth_rate_buckets(window_start);
ALTER TABLE app_internal.auth_rate_buckets ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_internal.auth_rate_buckets FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE app_internal.auth_rate_buckets FROM PUBLIC;

CREATE FUNCTION app_internal.check_auth_rate_limit(
  p_action text,
  p_subject_hash text
)
RETURNS TABLE(allowed boolean, retry_after integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_policy app_internal.auth_rate_policies%ROWTYPE;
  v_bucket app_internal.auth_rate_buckets%ROWTYPE;
  v_now timestamptz := clock_timestamp();
  v_elapsed numeric;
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
    RETURN QUERY SELECT true, 0;
    RETURN;
  END IF;
  v_elapsed := extract(epoch FROM (v_now - v_bucket.window_start));
  IF v_elapsed >= v_policy.window_seconds OR v_bucket.count < v_policy.max_requests THEN
    RETURN QUERY SELECT true, 0;
    RETURN;
  END IF;
  RETURN QUERY SELECT false, greatest(1, ceil(v_policy.window_seconds - v_elapsed)::integer);
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.check_auth_rate_limit(text, text) FROM PUBLIC;

CREATE FUNCTION app_internal.consume_auth_rate_limit(
  p_action text,
  p_subject_hash text
)
RETURNS TABLE(allowed boolean, retry_after integer, just_blocked boolean)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_policy app_internal.auth_rate_policies%ROWTYPE;
  v_bucket app_internal.auth_rate_buckets%ROWTYPE;
  v_now timestamptz := clock_timestamp();
  v_elapsed numeric;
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
    WHERE window_start < v_now - interval '2 days'
    LIMIT 100
  );

  INSERT INTO app_internal.auth_rate_buckets(action, subject_hash, window_start, count, notified)
  VALUES (p_action, p_subject_hash, v_now, 0, false)
  ON CONFLICT (action, subject_hash) DO NOTHING;

  SELECT * INTO STRICT v_bucket FROM app_internal.auth_rate_buckets
    WHERE action = p_action AND subject_hash = p_subject_hash
    FOR UPDATE;

  v_elapsed := extract(epoch FROM (v_now - v_bucket.window_start));
  IF v_elapsed >= v_policy.window_seconds THEN
    UPDATE app_internal.auth_rate_buckets
      SET window_start = v_now, count = 1, notified = false
      WHERE action = p_action AND subject_hash = p_subject_hash;
    RETURN QUERY SELECT true, 0, false;
    RETURN;
  END IF;

  IF v_bucket.count >= v_policy.max_requests THEN
    IF NOT v_bucket.notified THEN
      UPDATE app_internal.auth_rate_buckets
        SET notified = true
        WHERE action = p_action AND subject_hash = p_subject_hash;
      RETURN QUERY SELECT false, greatest(1, ceil(v_policy.window_seconds - v_elapsed)::integer), true;
    ELSE
      RETURN QUERY SELECT false, greatest(1, ceil(v_policy.window_seconds - v_elapsed)::integer), false;
    END IF;
    RETURN;
  END IF;

  UPDATE app_internal.auth_rate_buckets
    SET count = count + 1
    WHERE action = p_action AND subject_hash = p_subject_hash;
  RETURN QUERY SELECT true, 0, false;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.consume_auth_rate_limit(text, text) FROM PUBLIC;

CREATE FUNCTION app_internal.reset_auth_rate_limit(
  p_action text,
  p_subject_hash text
)
RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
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
$function$;
REVOKE ALL ON FUNCTION app_internal.reset_auth_rate_limit(text, text) FROM PUBLIC;

-- ============================================================================
-- 3. Redacted Security Activity (ST-24, D39, ENT-M10-15, AC-M10-26..27)
-- ============================================================================

CREATE TABLE account_platform.security_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  event_type text NOT NULL CHECK (
    event_type IN (
      'login_succeeded',
      'login_failed',
      'login_rate_limited',
      'logout',
      'session_revoked',
      'other_sessions_revoked',
      'password_recovery_requested',
      'password_changed',
      'mfa_setup_started',
      'mfa_verified',
      'mfa_failed',
      'mfa_recovery_issued',
      'mfa_recovery_replaced',
      'mfa_enabled',
      'mfa_cancelled',
      'mfa_removal_started',
      'mfa_removed',
      'mfa_rate_limited'
    )
  ),
  outcome text NOT NULL CHECK (outcome IN ('allowed', 'denied', 'rate_limited')),
  summary text NOT NULL CHECK (length(summary) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX security_events_by_account
  ON account_platform.security_events(account_id, created_at DESC, id DESC);
ALTER TABLE account_platform.security_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_platform.security_events FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE account_platform.security_events FROM PUBLIC;

CREATE FUNCTION app_internal.security_event_summary(p_event_type text)
RETURNS text
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $function$
  SELECT CASE p_event_type
    WHEN 'login_succeeded' THEN 'Đăng nhập thành công'
    WHEN 'login_failed' THEN 'Đăng nhập không thành công'
    WHEN 'login_rate_limited' THEN 'Tạm giới hạn thử đăng nhập'
    WHEN 'logout' THEN 'Đăng xuất phiên hiện tại'
    WHEN 'session_revoked' THEN 'Thu hồi một phiên đăng nhập'
    WHEN 'other_sessions_revoked' THEN 'Đăng xuất các thiết bị khác'
    WHEN 'password_recovery_requested' THEN 'Yêu cầu đặt lại mật khẩu'
    WHEN 'password_changed' THEN 'Thay đổi mật khẩu'
    WHEN 'mfa_setup_started' THEN 'Bắt đầu thiết lập xác thực hai bước'
    WHEN 'mfa_verified' THEN 'Xác minh ứng dụng TOTP'
    WHEN 'mfa_failed' THEN 'Xác thực hai bước không thành công'
    WHEN 'mfa_recovery_issued' THEN 'Cấp mã khôi phục xác thực hai bước'
    WHEN 'mfa_recovery_replaced' THEN 'Thay thế mã khôi phục xác thực hai bước'
    WHEN 'mfa_enabled' THEN 'Đã bật xác thực hai bước'
    WHEN 'mfa_cancelled' THEN 'Hủy thiết lập xác thực hai bước đang chờ'
    WHEN 'mfa_removal_started' THEN 'Bắt đầu gỡ xác thực hai bước'
    WHEN 'mfa_removed' THEN 'Đã gỡ xác thực hai bước'
    WHEN 'mfa_rate_limited' THEN 'Tạm giới hạn thử mã xác thực hai bước'
    ELSE NULL
  END;
$function$;
REVOKE ALL ON FUNCTION app_internal.security_event_summary(text) FROM PUBLIC;

-- Session-authenticated writer: strictly writes for caller's own account only.
CREATE FUNCTION app_internal.record_my_security_event(
  p_session_hash text,
  p_event_type text,
  p_outcome text
)
RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_summary text := app_internal.security_event_summary(p_event_type);
  v_id uuid;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  IF v_summary IS NULL OR p_outcome NOT IN ('allowed', 'denied', 'rate_limited') THEN
    RAISE EXCEPTION 'invalid security event' USING ERRCODE = '22023';
  END IF;
  INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
  VALUES (v_actor, p_event_type, p_outcome, v_summary)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.record_my_security_event(text, text, text) FROM PUBLIC;

-- Server-side audit reader for ST-24: strictly returns caller's own redacted
-- security events and M10 audit events. Never returns Partner events or secrets.
CREATE FUNCTION app_internal.list_my_security_activity(
  p_session_hash text,
  p_limit integer DEFAULT 50
)
RETURNS TABLE(
  id uuid,
  source text,
  event_type text,
  outcome text,
  summary text,
  created_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
  WITH caller AS (
    SELECT app_internal.session_actor(p_session_hash) AS actor
  )
  SELECT * FROM (
    SELECT
      e.id,
      'security'::text AS source,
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
      'audit'::text AS source,
      a.action AS event_type,
      'allowed'::text AS outcome,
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
        ELSE 'Hoạt động tài khoản (' || left(regexp_replace(a.action, '[^a-zA-Z0-9._-]', '', 'g'), 48) || ')'
      END AS summary,
      a.recorded_at AS created_at
    FROM app_internal.audit_events a
    CROSS JOIN caller c
    WHERE c.actor IS NOT NULL
      AND a.actor_id = c.actor
      AND a.module = 'M10'
  ) combined
  ORDER BY created_at DESC, id DESC
  LIMIT least(greatest(coalesce(p_limit, 50), 1), 100);
$function$;
REVOKE ALL ON FUNCTION app_internal.list_my_security_activity(text, integer) FROM PUBLIC;

-- Transactional security event recording inside core credential/MFA/session commands
-- (eliminates dropped audits, false positives on failed revokes, and missing events).

CREATE OR REPLACE FUNCTION app_internal.begin_mfa_enrollment(
  p_token_hash text, p_provider_token text, p_enrollment_id uuid
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE actor uuid; claims jsonb; existing account_platform.mfa_enrollments%ROWTYPE;
BEGIN
  actor := app_internal.session_actor(p_token_hash);
  claims := app_internal.provider_claims(p_provider_token);
  IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::uuid THEN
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
    VALUES (actor, 'mfa_setup_started', 'allowed', app_internal.security_event_summary('mfa_setup_started'));
  RETURN p_enrollment_id;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.begin_mfa_enrollment(text, text, uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.record_mfa_factor(
  p_token_hash text, p_provider_token text, p_enrollment_id uuid,
  p_expected_version bigint, p_factor_id uuid, p_verified boolean
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE actor uuid; claims jsonb; enrollment account_platform.mfa_enrollments%ROWTYPE;
  result_version bigint;
BEGIN
  actor := app_internal.session_actor(p_token_hash);
  claims := app_internal.provider_claims(p_provider_token);
  IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::uuid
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
    OR (enrollment.provider_factor_id IS NOT NULL AND enrollment.provider_factor_id <> p_factor_id)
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
$function$;
REVOKE ALL ON FUNCTION app_internal.record_mfa_factor(text, text, uuid, bigint, uuid, boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.record_mfa_recovery(
  p_token_hash text, p_provider_token text, p_enrollment_id uuid,
  p_expected_version bigint, p_receipt_hash text, p_acknowledge boolean
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE actor uuid; claims jsonb; enrollment account_platform.mfa_enrollments%ROWTYPE;
  result_version bigint; ev_type text;
BEGIN
  actor := app_internal.session_actor(p_token_hash);
  claims := app_internal.provider_claims(p_provider_token);
  IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::uuid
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
      IF enrollment.recovery_receipt_hash = p_receipt_hash THEN RETURN enrollment.version; END IF;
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
$function$;
REVOKE ALL ON FUNCTION app_internal.record_mfa_recovery(text, text, uuid, bigint, text, boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.replace_mfa_recovery_receipt(
  p_token_hash text, p_provider_token text, p_enrollment_id uuid,
  p_expected_version bigint, p_receipt_hash text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE actor uuid; claims jsonb; enrollment account_platform.mfa_enrollments%ROWTYPE;
  result_version bigint;
BEGIN
  actor := app_internal.session_actor(p_token_hash);
  claims := app_internal.provider_claims(p_provider_token);
  IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::uuid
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
  IF enrollment.recovery_receipt_hash = p_receipt_hash THEN RETURN enrollment.version; END IF;
  UPDATE account_platform.mfa_enrollments SET recovery_receipt_hash = p_receipt_hash,
    recovery_issued_at = coalesce(recovery_issued_at, clock_timestamp())
    WHERE id = enrollment.id RETURNING version INTO result_version;
  INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, 'mfa_recovery_replaced', 'allowed', app_internal.security_event_summary('mfa_recovery_replaced'));
  RETURN result_version;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.replace_mfa_recovery_receipt(text, text, uuid, bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.cancel_pending_mfa(
  p_token_hash text, p_provider_token text, p_enrollment_id uuid, p_expected_version bigint
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE actor uuid; claims jsonb; enrollment account_platform.mfa_enrollments%ROWTYPE;
BEGIN
  actor := app_internal.session_actor(p_token_hash);
  claims := app_internal.provider_claims(p_provider_token);
  IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::uuid THEN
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
  UPDATE account_platform.mfa_enrollments SET state = 'cancelling' WHERE id = enrollment.id;
  UPDATE account_platform.mfa_enrollments SET state = 'cancelled' WHERE id = enrollment.id;
  INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, 'mfa_cancelled', 'allowed', app_internal.security_event_summary('mfa_cancelled'));
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.cancel_pending_mfa(text, text, uuid, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.authorize_mfa_removal(
  p_token_hash text, p_provider_token text, p_enrollment_id uuid,
  p_expected_version bigint, p_receipt_hash text
) RETURNS text LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE actor uuid; claims jsonb; enrollment account_platform.mfa_enrollments%ROWTYPE; next_state text;
BEGIN
  actor := app_internal.session_actor(p_token_hash);
  claims := app_internal.provider_claims(p_provider_token);
  IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::uuid
    OR claims->>'aal' IS DISTINCT FROM 'aal2' OR p_receipt_hash IS NULL
    OR p_receipt_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id = actor FOR UPDATE;
  SELECT * INTO enrollment FROM account_platform.mfa_enrollments
    WHERE id = p_enrollment_id AND account_id = actor FOR UPDATE;
  IF NOT FOUND OR app_internal.session_actor(p_token_hash) IS DISTINCT FROM actor
    OR enrollment.state NOT IN ('pending', 'verified', 'enabled')
    OR enrollment.provider_factor_id IS NULL
    OR enrollment.version IS DISTINCT FROM p_expected_version THEN
    RAISE EXCEPTION 'Enrollment transition denied' USING ERRCODE = '23514';
  END IF;
  next_state := CASE WHEN enrollment.state = 'enabled' THEN 'disabling' ELSE 'cancelling' END;
  UPDATE account_platform.mfa_enrollments SET state = next_state, removal_receipt_hash = p_receipt_hash,
    recovery_receipt_hash = NULL WHERE id = enrollment.id;
  INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, 'mfa_removal_started', 'allowed', app_internal.security_event_summary('mfa_removal_started'));
  RETURN next_state;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.authorize_mfa_removal(text, text, uuid, bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.finish_credential_change(
  p_token text,
  p_id uuid,
  p_receipt text
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $function$
DECLARE
  actor uuid;
  change account_platform.credential_changes%ROWTYPE;
BEGIN
  actor := (app_internal.provider_claims(p_token)->>'sub')::uuid;
  PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Credential change denied'; END IF;
  SELECT * INTO change FROM account_platform.credential_changes
    WHERE id = p_id AND account_id = actor FOR UPDATE;
  IF NOT FOUND OR change.completed_at IS NOT NULL OR p_receipt IS DISTINCT FROM change.receipt_hash THEN
    RAISE EXCEPTION 'Credential change denied';
  END IF;
  PERFORM app_internal.invalidate_credential_sessions(p_token, gen_random_uuid());
  UPDATE account_platform.credential_changes SET completed_at = clock_timestamp() WHERE id = p_id;
  INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, 'password_changed', 'allowed', app_internal.security_event_summary('password_changed'));
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.finish_credential_change(text, uuid, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.finish_mfa_removal(
  p_provider_token text,
  p_enrollment_id uuid,
  p_receipt_hash text
)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $function$
DECLARE
  claims jsonb;
  actor uuid;
  account_state text;
  enrollment account_platform.mfa_enrollments%ROWTYPE;
  final_state text;
  ev_type text;
BEGIN
  claims := app_internal.provider_claims(p_provider_token);
  actor := (claims->>'sub')::uuid;
  SELECT state INTO account_state FROM account_platform.accounts WHERE id = actor FOR UPDATE;
  IF account_state IS DISTINCT FROM 'active' OR p_receipt_hash IS NULL THEN
    RAISE EXCEPTION 'Authentication denied' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO enrollment FROM account_platform.mfa_enrollments
    WHERE id = p_enrollment_id AND account_id = actor FOR UPDATE;
  IF NOT FOUND OR enrollment.state NOT IN ('cancelling', 'disabling')
    OR enrollment.removal_receipt_hash IS DISTINCT FROM p_receipt_hash THEN
    RAISE EXCEPTION 'Removal authorization denied' USING ERRCODE = '28000';
  END IF;
  final_state := CASE WHEN enrollment.state = 'disabling' THEN 'disabled' ELSE 'cancelled' END;
  UPDATE account_platform.mfa_enrollments
    SET state = final_state, removal_receipt_hash = NULL
    WHERE id = enrollment.id;
  ev_type := CASE WHEN final_state = 'disabled' THEN 'mfa_removed' ELSE 'mfa_cancelled' END;
  INSERT INTO account_platform.security_events(account_id, event_type, outcome, summary)
    VALUES (actor, ev_type, 'allowed', app_internal.security_event_summary(ev_type));
  RETURN final_state;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.finish_mfa_removal(text, uuid, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.revoke_session(p_token_hash text, p_session_id uuid)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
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
    SELECT actor_id, 'session_revoked', 'allowed', app_internal.security_event_summary('session_revoked')
    FROM recorded
    RETURNING id
  )
  SELECT EXISTS (SELECT 1 FROM recorded);
$function$;
REVOKE ALL ON FUNCTION app_internal.revoke_session(text, uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.revoke_other_sessions(p_token_hash text)
RETURNS integer LANGUAGE sql VOLATILE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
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
    SELECT actor_id, 'other_sessions_revoked', 'allowed', app_internal.security_event_summary('other_sessions_revoked')
    FROM (SELECT DISTINCT actor_id FROM recorded) d
    RETURNING id
  )
  SELECT count(*)::integer FROM recorded;
$function$;
REVOKE ALL ON FUNCTION app_internal.revoke_other_sessions(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.issue_verified_session(
  p_provider_token text, p_display_name text, p_session_id uuid,
  p_token_hash text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE account_state text; claims jsonb; p_account_id uuid; p_expires_at timestamptz;
BEGIN
  claims := app_internal.provider_claims(p_provider_token);
  p_account_id := (claims->>'sub')::uuid;
  p_expires_at := to_timestamp((claims->>'exp')::double precision);
  IF p_expires_at IS NULL OR p_expires_at <= clock_timestamp() THEN
    RAISE EXCEPTION 'Session issuance denied';
  END IF;
  INSERT INTO account_platform.accounts(id, state) VALUES (p_account_id, 'active')
    ON CONFLICT (id) DO NOTHING;
  SELECT state INTO account_state FROM account_platform.accounts
    WHERE id = p_account_id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM account_platform.accounts WHERE id = p_account_id
      AND credentials_invalid_before IS NOT NULL
      AND (claims->>'iat')::numeric <= credentials_invalid_before) THEN
    RAISE EXCEPTION 'Session issuance denied' USING ERRCODE = '28000';
  END IF;
  IF EXISTS (SELECT 1 FROM account_platform.credential_changes WHERE account_id = p_account_id AND completed_at IS NULL) THEN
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
    VALUES (p_account_id, 'login_succeeded', 'allowed', app_internal.security_event_summary('login_succeeded'));
  RETURN p_session_id;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.issue_verified_session(text, text, uuid, text) FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION
      app_internal.inspect_pairing_invitation(text, uuid, text),
      app_internal.list_my_spaces(text),
      app_internal.check_auth_rate_limit(text, text),
      app_internal.consume_auth_rate_limit(text, text),
      app_internal.reset_auth_rate_limit(text, text),
      app_internal.record_my_security_event(text, text, text),
      app_internal.list_my_security_activity(text, integer),
      app_internal.begin_mfa_enrollment(text, text, uuid),
      app_internal.record_mfa_factor(text, text, uuid, bigint, uuid, boolean),
      app_internal.record_mfa_recovery(text, text, uuid, bigint, text, boolean),
      app_internal.replace_mfa_recovery_receipt(text, text, uuid, bigint, text),
      app_internal.cancel_pending_mfa(text, text, uuid, bigint),
      app_internal.authorize_mfa_removal(text, text, uuid, bigint, text),
      app_internal.finish_credential_change(text, uuid, text),
      app_internal.finish_mfa_removal(text, uuid, text),
      app_internal.revoke_session(text, uuid),
      app_internal.revoke_other_sessions(text),
      app_internal.issue_verified_session(text, text, uuid, text)
    TO ourspace_runtime;
  END IF;
END;
$runtime$;
