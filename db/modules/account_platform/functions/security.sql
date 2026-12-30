-- Account Platform / Security

CREATE FUNCTION app_internal.record_my_security_event(
    p_session_hash TEXT,
    p_event_type TEXT,
    p_outcome TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_summary TEXT := app_internal.security_event_summary(p_event_type);
    v_id UUID;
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
$$;

CREATE FUNCTION app_internal.security_event_summary(p_event_type TEXT)
RETURNS TEXT
LANGUAGE sql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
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
$$;
