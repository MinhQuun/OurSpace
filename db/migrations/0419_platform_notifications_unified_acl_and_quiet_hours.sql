-- Stage 13.06: Unified Notification Center ACL, read_all/read/hide/open reauthorization,
-- strict preferences validation, DEC-07 event-identity dedup, Quiet Hours preserving inbox records,
-- and non-failing essential M10 security/lifecycle alert producers.
-- Covers M10 D26-D29, P0-M10-06, AC-M10-55..66, QA-15, QA-19, QA-20, CT-06, REV-0105, REV-0106.

-- 1. Unified live visibility predicate shared by list, count, read, read_all, hide, and open.
CREATE FUNCTION app_internal.notification_row_visible(
  p_session_hash text,
  p_notif account_platform.notifications
)
RETURNS boolean
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
BEGIN
  IF v_actor IS NULL OR p_notif.id IS NULL THEN
    RETURN false;
  END IF;
  IF p_notif.recipient_id <> v_actor
     OR p_notif.hidden_at IS NOT NULL
     OR (p_notif.expires_at IS NOT NULL AND p_notif.expires_at <= now()) THEN
    RETURN false;
  END IF;

  IF p_notif.source_module IS NULL AND p_notif.source_id IS NULL THEN
    RETURN true;
  END IF;

  IF p_notif.source_module = 'M10' THEN
    IF p_notif.source_id IS NOT NULL THEN
      RETURN false;
    END IF;
    IF p_notif.space_id IS NULL THEN
      RETURN true;
    END IF;
    RETURN EXISTS (
      SELECT 1
      FROM account_platform.couple_memberships m
      WHERE m.space_id = p_notif.space_id
        AND m.account_id = v_actor
    );
  END IF;

  IF p_notif.source_module = 'M08' AND p_notif.notification_type = 'm08_capsule_ready' THEN
    RETURN p_notif.source_id IS NOT NULL
      AND p_notif.space_id = app_internal.m08_capsule_space(p_notif.source_id)
      AND p_notif.dedup_key = 'm08:capsule:' || p_notif.source_id
      AND p_notif.link_href = '/special-moments/capsules/' || p_notif.source_id
      AND EXISTS (
        SELECT 1 FROM app_internal.available_time_capsules(p_session_hash, p_notif.source_id)
      );
  END IF;

  IF p_notif.source_module = 'M08' AND p_notif.notification_type = 'm08_letter_delivered' THEN
    RETURN p_notif.source_id IS NOT NULL
      AND p_notif.dedup_key = 'm08:letter:' || p_notif.source_id
      AND p_notif.link_href = '/special-moments/letters/' || p_notif.source_id
      AND EXISTS (
        SELECT 1
        FROM special_moments.love_letters l
        JOIN account_platform.resources r ON r.id = l.id AND r.deleted_at IS NULL
        JOIN account_platform.couple_spaces s ON s.id = l.space_id AND s.state = 'active'
        WHERE l.id = p_notif.source_id
          AND l.space_id = p_notif.space_id
          AND l.recipient_id = v_actor
          AND l.state = 'delivered'
      )
      AND app_internal.m08_reveal_policy(p_notif.space_id) = 'Allowed'
      AND app_internal.can_read_resource(p_session_hash, p_notif.source_id);
  END IF;

  IF p_notif.source_module = 'M08' AND p_notif.notification_type = 'm08_surprise_revealed' THEN
    RETURN p_notif.source_id IS NOT NULL
      AND p_notif.dedup_key = 'm08:surprise:' || p_notif.source_id
      AND p_notif.link_href = '/special-moments/surprises/' || p_notif.source_id
      AND EXISTS (
        SELECT 1
        FROM special_moments.secret_surprises s
        JOIN account_platform.resources r ON r.id = s.id AND r.deleted_at IS NULL
        JOIN account_platform.couple_spaces cs ON cs.id = s.space_id AND cs.state = 'active'
        WHERE s.id = p_notif.source_id
          AND s.space_id = p_notif.space_id
          AND s.recipient_id = v_actor
          AND s.state = 'revealed'
      )
      AND app_internal.m08_reveal_policy(p_notif.space_id) = 'Allowed'
      AND app_internal.can_read_resource(p_session_hash, p_notif.source_id);
  END IF;

  IF p_notif.source_module = 'M09' THEN
    RETURN app_internal.m09_notification_visible(p_session_hash, p_notif.id);
  END IF;

  RETURN p_notif.source_id IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM account_platform.resources r
      WHERE r.id = p_notif.source_id
        AND r.module = p_notif.source_module
        AND r.deleted_at IS NULL
    )
    AND app_internal.can_read_resource(p_session_hash, p_notif.source_id);
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.notification_row_visible(text, account_platform.notifications) FROM PUBLIC;

-- 2. Harden all 5 Notification Center read/count/mutate RPCs to enforce live source ACL uniformly.
CREATE OR REPLACE FUNCTION app_internal.read_notifications(
  p_session_hash text,
  p_limit integer DEFAULT 50,
  p_include_read boolean DEFAULT true
)
RETURNS TABLE(
  id uuid,
  notification_type text,
  space_id uuid,
  source_module text,
  source_id uuid,
  title_key text,
  body_key text,
  link_href text,
  priority text,
  is_essential boolean,
  read_at timestamptz,
  created_at timestamptz
)
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
  SELECT
    n.id, n.notification_type, n.space_id, n.source_module, n.source_id,
    n.title_key, n.body_key, n.link_href, n.priority, n.is_essential,
    n.read_at, n.created_at
  FROM account_platform.notifications n
  WHERE n.recipient_id = app_internal.session_actor(p_session_hash)
    AND (p_include_read OR n.read_at IS NULL)
    AND app_internal.notification_row_visible(p_session_hash, n)
  ORDER BY n.created_at DESC, n.id DESC
  LIMIT GREATEST(1, LEAST(coalesce(p_limit, 50), 100));
$fn$;

CREATE OR REPLACE FUNCTION app_internal.unread_notification_count(p_session_hash text)
RETURNS bigint
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
  SELECT count(*)
  FROM account_platform.notifications n
  WHERE n.recipient_id = app_internal.session_actor(p_session_hash)
    AND n.read_at IS NULL
    AND app_internal.notification_row_visible(p_session_hash, n);
$fn$;

CREATE OR REPLACE FUNCTION app_internal.mark_notification_read(
  p_session_hash text,
  p_notification uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_row account_platform.notifications%ROWTYPE;
BEGIN
  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL OR p_notification IS NULL THEN
    RETURN false;
  END IF;
  SELECT * INTO v_row
  FROM account_platform.notifications
  WHERE id = p_notification
    AND recipient_id = v_actor
  FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.notification_row_visible(p_session_hash, v_row) THEN
    RETURN false;
  END IF;
  UPDATE account_platform.notifications
  SET read_at = coalesce(read_at, now())
  WHERE id = p_notification
    AND recipient_id = v_actor;
  INSERT INTO account_platform.notification_audit(actor_id, notification_id, action, space_id)
  VALUES(v_actor, p_notification, 'read', v_row.space_id);
  RETURN true;
END;
$fn$;

CREATE OR REPLACE FUNCTION app_internal.mark_all_notifications_read(p_session_hash text)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_updated bigint := 0;
BEGIN
  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN
    RETURN 0;
  END IF;
  WITH target AS (
    SELECT n.id
    FROM account_platform.notifications n
    WHERE n.recipient_id = v_actor
      AND n.read_at IS NULL
      AND app_internal.notification_row_visible(p_session_hash, n)
    ORDER BY n.id
    FOR UPDATE
  ),
  up AS (
    UPDATE account_platform.notifications n
    SET read_at = now()
    FROM target t
    WHERE n.id = t.id
    RETURNING n.id
  )
  SELECT count(*) INTO v_updated FROM up;
  IF v_updated > 0 THEN
    INSERT INTO account_platform.notification_audit(actor_id, action)
    VALUES(v_actor, 'read_all');
  END IF;
  RETURN v_updated;
END;
$fn$;

CREATE OR REPLACE FUNCTION app_internal.hide_notification(
  p_session_hash text,
  p_notification uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_row account_platform.notifications%ROWTYPE;
BEGIN
  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL OR p_notification IS NULL THEN
    RETURN false;
  END IF;
  SELECT * INTO v_row
  FROM account_platform.notifications
  WHERE id = p_notification
    AND recipient_id = v_actor
  FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.notification_row_visible(p_session_hash, v_row) THEN
    RETURN false;
  END IF;
  UPDATE account_platform.notifications
  SET hidden_at = coalesce(hidden_at, now())
  WHERE id = p_notification
    AND recipient_id = v_actor;
  INSERT INTO account_platform.notification_audit(actor_id, notification_id, action, space_id)
  VALUES(v_actor, p_notification, 'hide', v_row.space_id);
  RETURN true;
END;
$fn$;

-- 3. Live deep-link reauthorization before opening a notification target.
--    Never marks M08 Letter/Capsule opened or alters RSVP/Approval state.
CREATE FUNCTION app_internal.open_notification_target(
  p_session_hash text,
  p_notification_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_row account_platform.notifications%ROWTYPE;
  v_href text;
BEGIN
  IF v_actor IS NULL OR p_notification_id IS NULL THEN
    RETURN jsonb_build_object('available', false);
  END IF;
  SELECT * INTO v_row
  FROM account_platform.notifications
  WHERE id = p_notification_id
    AND recipient_id = v_actor;
  IF NOT FOUND OR NOT app_internal.notification_row_visible(p_session_hash, v_row) THEN
    RETURN jsonb_build_object('available', false);
  END IF;
  IF v_row.source_module = 'M09' THEN
    RETURN app_internal.m09_resolve_notification_link(p_session_hash, v_row.id);
  END IF;
  v_href := v_row.link_href;
  IF v_href IS NULL OR v_href !~ '^/(?!/)([a-zA-Z0-9/_-]+)$' THEN
    RETURN jsonb_build_object('available', false);
  END IF;
  RETURN jsonb_build_object(
    'available', true,
    'href', v_href,
    'sourceModule', v_row.source_module,
    'notificationType', v_row.notification_type
  );
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.open_notification_target(text, uuid) FROM PUBLIC;

-- 4. Harden update_notification_preferences (strict JSON object/boolean validation,
--    essential security alerts cannot be disabled, canonical lock ordering).
CREATE OR REPLACE FUNCTION app_internal.update_notification_preferences(
  p_session_hash text,
  p_command uuid,
  p_version bigint,
  p_enabled boolean,
  p_quiet_enabled boolean,
  p_quiet_start integer,
  p_quiet_end integer,
  p_type_preferences jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  actor uuid;
  cur_version bigint;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  res uuid;
  kv record;
  key_count integer := 0;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  IF p_command IS NULL
     OR p_version IS NULL
     OR p_version < 0
     OR p_enabled IS NULL
     OR p_quiet_enabled IS NULL
     OR p_quiet_start IS NULL OR p_quiet_start < 0 OR p_quiet_start > 1439
     OR p_quiet_end IS NULL OR p_quiet_end < 0 OR p_quiet_end > 1439
     OR p_type_preferences IS NULL
     OR jsonb_typeof(p_type_preferences) <> 'object' THEN
    RAISE EXCEPTION 'invalid preferences' USING ERRCODE = '22023';
  END IF;

  FOR kv IN SELECT key, value FROM jsonb_each(p_type_preferences) LOOP
    key_count := key_count + 1;
    IF key_count > 32
       OR kv.key !~ '^[a-z][a-z0-9_]{0,63}$'
       OR jsonb_typeof(kv.value) <> 'boolean' THEN
      RAISE EXCEPTION 'invalid preferences' USING ERRCODE = '22023';
    END IF;
    -- BR-M10-62: essential security notifications cannot be disabled.
    IF kv.key = 'security' AND kv.value = 'false'::jsonb THEN
      RAISE EXCEPTION 'invalid preferences' USING ERRCODE = '22023';
    END IF;
  END LOOP;

  PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = actor
      AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  fingerprint := encode(
    sha256(
      convert_to(
        jsonb_build_array(
          p_version, p_enabled, p_quiet_enabled, p_quiet_start, p_quiet_end, p_type_preferences
        )::text,
        'UTF8'
      )
    ),
    'hex'
  );
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
  IF FOUND THEN
    IF prior.module <> 'M10'
       OR prior.action <> 'notifications.preferences.update'
       OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT version INTO cur_version
  FROM account_platform.notification_preferences
  WHERE account_id = actor
  FOR UPDATE;
  IF coalesce(cur_version, 0) <> p_version THEN
    RAISE EXCEPTION 'preferences conflict' USING ERRCODE = '23505';
  END IF;

  IF cur_version IS NULL THEN
    INSERT INTO account_platform.notification_preferences(
      account_id, version, enabled, quiet_hours_enabled,
      quiet_start_minutes, quiet_end_minutes, type_preferences, updated_at
    )
    VALUES(
      actor, 1, p_enabled, p_quiet_enabled,
      p_quiet_start, p_quiet_end, p_type_preferences, now()
    )
    RETURNING account_id INTO res;
  ELSE
    UPDATE account_platform.notification_preferences
    SET version = cur_version + 1,
        enabled = p_enabled,
        quiet_hours_enabled = p_quiet_enabled,
        quiet_start_minutes = p_quiet_start,
        quiet_end_minutes = p_quiet_end,
        type_preferences = p_type_preferences,
        updated_at = now()
    WHERE account_id = actor
    RETURNING account_id INTO res;
  END IF;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES(actor, p_command, 'M10', 'notifications.preferences.update', fingerprint, res);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
  VALUES(gen_random_uuid(), actor, p_command, 'M10', 'notifications.preferences.update', res);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
  VALUES(
    gen_random_uuid(), actor, p_command, 'M10', res,
    (SELECT version FROM account_platform.notification_preferences WHERE account_id = actor),
    'notifications.preferences.updated'
  );
  RETURN res;
END;
$fn$;

-- 5. DEC-07 internal producer helper (strict event-identity dedup, no minute grouping,
--    essential alerts bypass enabled=false and Quiet Hours, Quiet Hours lowers priority while keeping inbox row).
CREATE FUNCTION app_internal.enqueue_platform_notification(
  p_recipient_id uuid,
  p_space_id uuid,
  p_notification_type text,
  p_source_module text,
  p_source_id uuid,
  p_title_key text,
  p_body_key text,
  p_link_href text,
  p_dedup_key text,
  p_is_essential boolean DEFAULT false,
  p_event_at timestamptz DEFAULT clock_timestamp()
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_enabled boolean := true;
  v_type_enabled boolean := true;
  v_quiet boolean := false;
  v_priority text := 'normal';
  v_body text := p_body_key;
  v_inserted integer := 0;
BEGIN
  IF p_recipient_id IS NULL OR p_notification_type IS NULL OR p_dedup_key IS NULL THEN
    RETURN false;
  END IF;
  IF p_link_href IS NOT NULL AND p_link_href !~ '^/(?!/)([a-zA-Z0-9/_-]+)$' THEN
    RETURN false;
  END IF;

  IF p_is_essential THEN
    v_priority := 'high';
  ELSE
    SELECT coalesce(p.enabled, true),
           p.type_preferences->p_notification_type IS DISTINCT FROM 'false'::jsonb
    INTO v_enabled, v_type_enabled
    FROM (SELECT 1) one
    LEFT JOIN account_platform.notification_preferences p ON p.account_id = p_recipient_id;
    IF NOT coalesce(v_enabled, true) OR NOT coalesce(v_type_enabled, true) THEN
      RETURN false;
    END IF;
    v_quiet := app_internal.m09_is_quiet_hours(p_recipient_id, coalesce(p_event_at, clock_timestamp()));
    IF v_quiet THEN
      v_priority := 'low';
      v_body := 'quiet.recorded';
    END IF;
  END IF;

  INSERT INTO account_platform.notifications(
    recipient_id, space_id, notification_type, source_module, source_id,
    title_key, body_key, link_href, priority, is_essential, created_at, dedup_key
  )
  VALUES(
    p_recipient_id, p_space_id, p_notification_type, p_source_module, p_source_id,
    p_title_key, v_body, p_link_href, v_priority, coalesce(p_is_essential, false),
    coalesce(p_event_at, clock_timestamp()), p_dedup_key
  )
  ON CONFLICT (recipient_id, dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;
  RETURN v_inserted > 0;
EXCEPTION WHEN OTHERS THEN
  -- DEC-07 / D29: notification failures must never roll back saved domain writes.
  RETURN false;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.enqueue_platform_notification(
  uuid, uuid, text, text, uuid, text, text, text, text, boolean, timestamptz
) FROM PUBLIC;

-- 6. Fix M08 notice producers so Quiet Hours records low-priority inbox items instead of dropping them,
--    while respecting per-account non-essential preferences and preserving exact dedup_key/link_href.
CREATE OR REPLACE FUNCTION app_internal.m08_capsule_notices()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  job record;
  c special_moments.time_capsules%ROWTYPE;
  target uuid;
  sent integer := 0;
  added integer;
  v_now timestamptz;
BEGIN
  v_now := app_internal.m08_now();
  FOR job IN
    SELECT o.*
    FROM app_internal.outbox o
    JOIN special_moments.time_capsules t ON t.id = o.source_id
    WHERE o.source_module = 'M08' AND o.event_type = 'capsule.due' AND o.completed_at IS NULL
      AND (
        (o.available_at <= v_now AND t.unlock_at <= v_now)
        OR t.state <> 'sealed' OR t.cancelled_at IS NOT NULL OR t.revoked_at IS NOT NULL
        OR t.version <> o.source_revision
      )
    ORDER BY o.available_at, o.event_id
    LIMIT 50
    FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      SELECT * INTO c FROM special_moments.time_capsules WHERE id = job.source_id FOR UPDATE NOWAIT;
      target := app_internal.m08_capsule_space(c.id);
      IF c.version = job.source_revision AND target IS NOT NULL AND c.unlock_at <= app_internal.m08_now()
         AND app_internal.m08_lock_pair(target) AND target = app_internal.m08_capsule_space(c.id) THEN
        INSERT INTO account_platform.notifications(
          recipient_id, space_id, notification_type, source_module, source_id,
          title_key, body_key, link_href, priority, is_essential, dedup_key
        )
        SELECT
          m.account_id,
          target,
          'm08_capsule_ready',
          'M08',
          c.id,
          'Có hộp thời gian đến hẹn',
          CASE WHEN q.is_quiet THEN 'quiet.recorded' END,
          '/special-moments/capsules/' || c.id,
          CASE WHEN q.is_quiet THEN 'low' ELSE 'normal' END,
          false,
          'm08:capsule:' || c.id
        FROM account_platform.couple_memberships m
        LEFT JOIN account_platform.notification_preferences p ON p.account_id = m.account_id
        CROSS JOIN LATERAL (SELECT app_internal.m09_is_quiet_hours(m.account_id, v_now) AS is_quiet) q
        WHERE m.space_id = target
          AND p.enabled IS NOT FALSE
          AND p.type_preferences->'m08_capsule_ready' IS DISTINCT FROM 'false'::jsonb
          AND p.type_preferences->'space' IS DISTINCT FROM 'false'::jsonb
          AND (
            EXISTS (
              SELECT 1 FROM special_moments.time_capsule_recipients rr
              WHERE rr.capsule_id = c.id AND rr.recipient_id = m.account_id AND rr.opened_at IS NULL
            )
            OR (
              c.content IS NOT NULL AND c.recipient_id = m.account_id AND c.opened_at IS NULL
              AND NOT EXISTS (
                SELECT 1 FROM special_moments.time_capsule_recipients rr WHERE rr.capsule_id = c.id
              )
            )
          )
        ON CONFLICT DO NOTHING;
        GET DIAGNOSTICS added = ROW_COUNT;
        sent := sent + added;
      END IF;
      UPDATE app_internal.outbox SET completed_at = clock_timestamp(), attempts = attempts + 1
      WHERE event_id = job.event_id;
    EXCEPTION WHEN OTHERS THEN
      UPDATE app_internal.outbox SET attempts = attempts + 1, available_at = app_internal.m08_now() + interval '1 minute'
      WHERE event_id = job.event_id;
    END;
  END LOOP;
  RETURN sent;
END $$;

CREATE OR REPLACE FUNCTION app_internal.m08_letter_notices()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  job record;
  sent integer := 0;
  v_quiet boolean;
  v_enabled boolean;
  v_type_ok boolean;
  v_space_ok boolean;
BEGIN
  FOR job IN
    SELECT o.event_id, o.source_id, l.space_id, l.recipient_id, l.delivered_revision, o.source_revision
    FROM app_internal.outbox o
    JOIN special_moments.love_letters l ON l.id = o.source_id
    WHERE o.source_module = 'M08' AND o.event_type = 'letter.delivered' AND o.completed_at IS NULL
      AND o.available_at <= app_internal.m08_now() AND l.state = 'delivered'
    ORDER BY o.available_at, o.event_id
    LIMIT 50
    FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      IF job.source_revision = job.delivered_revision AND app_internal.m08_lock_pair(job.space_id)
         AND EXISTS (
           SELECT 1 FROM account_platform.resource_grants g
           JOIN account_platform.resources r ON r.id = g.resource_id AND r.deleted_at IS NULL
           WHERE g.resource_id = job.source_id AND g.grantee_id = job.recipient_id
             AND g.space_id = job.space_id AND g.revoked_at IS NULL
           FOR SHARE OF g, r
         ) THEN
        SELECT coalesce(p.enabled, true),
               p.type_preferences->'m08_letter_delivered' IS DISTINCT FROM 'false'::jsonb,
               p.type_preferences->'space' IS DISTINCT FROM 'false'::jsonb
        INTO v_enabled, v_type_ok, v_space_ok
        FROM (SELECT 1) one
        LEFT JOIN account_platform.notification_preferences p ON p.account_id = job.recipient_id;
        IF coalesce(v_enabled, true) AND coalesce(v_type_ok, true) AND coalesce(v_space_ok, true) THEN
          v_quiet := app_internal.m09_is_quiet_hours(job.recipient_id, app_internal.m08_now());
          INSERT INTO account_platform.notifications(
            recipient_id, space_id, notification_type, source_module, source_id,
            title_key, body_key, link_href, priority, is_essential, dedup_key
          )
          VALUES(
            job.recipient_id, job.space_id, 'm08_letter_delivered', 'M08', job.source_id,
            'Bạn có thư mới',
            CASE WHEN v_quiet THEN 'quiet.recorded' END,
            '/special-moments/letters/' || job.source_id,
            CASE WHEN v_quiet THEN 'low' ELSE 'normal' END,
            false,
            'm08:letter:' || job.source_id
          )
          ON CONFLICT DO NOTHING;
          IF FOUND THEN sent := sent + 1; END IF;
        END IF;
      END IF;
      UPDATE app_internal.outbox SET completed_at = clock_timestamp(), attempts = attempts + 1
      WHERE event_id = job.event_id;
    EXCEPTION WHEN OTHERS THEN
      UPDATE app_internal.outbox SET attempts = attempts + 1, available_at = clock_timestamp() + interval '1 minute'
      WHERE event_id = job.event_id;
    END;
  END LOOP;
  RETURN sent;
END $$;

CREATE OR REPLACE FUNCTION app_internal.m08_surprise_notices()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  job record;
  sent integer := 0;
  v_quiet boolean;
  v_enabled boolean;
  v_type_ok boolean;
  v_space_ok boolean;
BEGIN
  FOR job IN
    SELECT o.event_id, o.source_id, l.space_id, l.recipient_id, l.version, o.source_revision
    FROM app_internal.outbox o
    JOIN special_moments.secret_surprises l ON l.id = o.source_id
    WHERE o.source_module = 'M08' AND o.event_type = 'surprise.revealed' AND o.completed_at IS NULL
      AND o.available_at <= app_internal.m08_now() AND l.state = 'revealed'
    ORDER BY o.available_at, o.event_id
    LIMIT 50
    FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      IF job.source_revision = job.version AND app_internal.m08_lock_pair(job.space_id)
         AND EXISTS (
           SELECT 1 FROM account_platform.resource_grants g
           JOIN account_platform.resources r ON r.id = g.resource_id AND r.deleted_at IS NULL
           WHERE g.resource_id = job.source_id AND g.grantee_id = job.recipient_id
             AND g.space_id = job.space_id AND g.revoked_at IS NULL
           FOR SHARE OF g, r
         ) THEN
        SELECT coalesce(p.enabled, true),
               p.type_preferences->'m08_surprise_revealed' IS DISTINCT FROM 'false'::jsonb,
               p.type_preferences->'space' IS DISTINCT FROM 'false'::jsonb
        INTO v_enabled, v_type_ok, v_space_ok
        FROM (SELECT 1) one
        LEFT JOIN account_platform.notification_preferences p ON p.account_id = job.recipient_id;
        IF coalesce(v_enabled, true) AND coalesce(v_type_ok, true) AND coalesce(v_space_ok, true) THEN
          v_quiet := app_internal.m09_is_quiet_hours(job.recipient_id, app_internal.m08_now());
          INSERT INTO account_platform.notifications(
            recipient_id, space_id, notification_type, source_module, source_id,
            title_key, body_key, link_href, priority, is_essential, dedup_key
          )
          VALUES(
            job.recipient_id, job.space_id, 'm08_surprise_revealed', 'M08', job.source_id,
            'Một bất ngờ đã sẵn sàng',
            CASE WHEN v_quiet THEN 'quiet.recorded' END,
            '/special-moments/surprises/' || job.source_id,
            CASE WHEN v_quiet THEN 'low' ELSE 'normal' END,
            false,
            'm08:surprise:' || job.source_id
          )
          ON CONFLICT DO NOTHING;
          IF FOUND THEN sent := sent + 1; END IF;
        END IF;
      END IF;
      UPDATE app_internal.outbox SET completed_at = clock_timestamp(), attempts = attempts + 1
      WHERE event_id = job.event_id;
    EXCEPTION WHEN OTHERS THEN
      UPDATE app_internal.outbox SET attempts = attempts + 1, available_at = app_internal.m08_now() + interval '1 minute'
      WHERE event_id = job.event_id;
    END;
  END LOOP;
  RETURN sent;
END $$;

-- 7. Fix M06 task assignment notices: keep low-priority inbox record during Quiet Hours
--    and isolate notification errors from rolling back saved domain writes (REV-0106).
CREATE OR REPLACE FUNCTION bucket_list.sync_assignment_notices()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  task_key uuid := (NEW.details->>'taskId')::uuid;
BEGIN
  IF NEW.action <> 'task.create' THEN
    UPDATE account_platform.notifications n
    SET hidden_at = clock_timestamp(), dedup_key = NULL
    WHERE n.source_module = 'M06'
      AND n.source_id = NEW.item_id
      AND n.dedup_key LIKE 'm06:assignment:%'
      AND (
        NEW.action = 'trash'
        OR NOT EXISTS (
          SELECT 1
          FROM bucket_list.tasks t
          JOIN bucket_list.task_assignees a ON a.task_id = t.id
          WHERE t.goal_id = NEW.item_id
            AND a.account_id = n.recipient_id
            AND n.dedup_key = 'm06:assignment:' || t.id::text
        )
      );
  END IF;
  IF NEW.action IN ('task.create', 'task.edit') THEN
    BEGIN
      INSERT INTO account_platform.notifications(
        recipient_id, notification_type, source_module, source_id,
        title_key, body_key, link_href, priority, dedup_key
      )
      SELECT
        a.account_id,
        'space',
        'M06',
        r.id,
        'Bạn được giao công việc',
        CASE WHEN q.is_quiet THEN 'quiet.recorded' END,
        '/bucket-list',
        CASE WHEN q.is_quiet THEN 'low' ELSE 'normal' END,
        'm06:assignment:' || a.task_id::text
      FROM bucket_list.task_assignees a
      JOIN account_platform.resources r ON r.id = NEW.item_id AND r.module = 'M06' AND r.kind = 'goal'
      LEFT JOIN account_platform.notification_preferences pref ON pref.account_id = a.account_id
      CROSS JOIN LATERAL (SELECT app_internal.m09_is_quiet_hours(a.account_id, now()) AS is_quiet) q
      WHERE a.task_id = task_key
        AND a.account_id <> NEW.actor_id
        AND NOT coalesce((NEW.details#>'{old,assignees}') ? a.account_id::text, false)
        AND bucket_list.goal_person_allowed(r.id, r.owner_id, a.account_id)
        AND app_internal.resource_actor_can_read(a.account_id, r.id)
        AND pref.enabled IS NOT FALSE
        AND pref.type_preferences->'space' IS DISTINCT FROM 'false'::jsonb
      ON CONFLICT (recipient_id, dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;
  RETURN NEW;
END $$;

-- 8. Non-failing essential M10 alert triggers (security events & Space disconnect/frozen).
CREATE FUNCTION app_internal.notify_essential_security_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.event_type IN ('password_changed', 'mfa_enabled', 'mfa_removed', 'login_rate_limited') THEN
    PERFORM app_internal.enqueue_platform_notification(
      NEW.account_id,
      NULL,
      'security',
      'M10',
      NULL,
      'security.' || NEW.event_type,
      NULL,
      '/account/security-activity',
      'm10:security:' || NEW.id::text,
      true,
      NEW.created_at
    );
  END IF;
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.notify_essential_security_event() FROM PUBLIC;

CREATE TRIGGER security_events_notify_essential
AFTER INSERT ON account_platform.security_events
FOR EACH ROW
EXECUTE FUNCTION app_internal.notify_essential_security_event();

CREATE FUNCTION app_internal.notify_space_frozen()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
BEGIN
  IF OLD.state IS DISTINCT FROM 'frozen' AND NEW.state = 'frozen' THEN
    PERFORM app_internal.enqueue_platform_notification(
      m.account_id,
      NEW.id,
      'space',
      'M10',
      NULL,
      'space.frozen',
      NULL,
      '/account/spaces',
      'm10:space:frozen:' || NEW.id::text || ':' || NEW.version::text,
      true,
      clock_timestamp()
    )
    FROM account_platform.couple_memberships m
    WHERE m.space_id = NEW.id;
  END IF;
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.notify_space_frozen() FROM PUBLIC;

CREATE TRIGGER couple_spaces_notify_frozen
AFTER UPDATE OF state ON account_platform.couple_spaces
FOR EACH ROW
WHEN (OLD.state IS DISTINCT FROM 'frozen' AND NEW.state = 'frozen')
EXECUTE FUNCTION app_internal.notify_space_frozen();

-- 9. Rate-limit policy & least-privilege runtime grants.
DO $policy$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
  FROM pg_constraint
  WHERE conrelid = 'app_internal.pairing_request_policies'::regclass
    AND conname = 'pairing_request_policies_action_check';
  IF v_def IS NOT NULL AND position('notifications_open' in v_def) = 0 THEN
    ALTER TABLE app_internal.pairing_request_policies
      DROP CONSTRAINT pairing_request_policies_action_check;
    EXECUTE format(
      'ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action = ''notifications_open'')',
      substring(v_def from 'CHECK \((.*)\)')
    );
  END IF;
END;
$policy$;

INSERT INTO app_internal.pairing_request_policies(action, max_requests, window_seconds)
VALUES ('notifications_open', 60, 60)
ON CONFLICT(action) DO NOTHING;

REVOKE ALL ON FUNCTION
  app_internal.read_notifications(text, integer, boolean),
  app_internal.unread_notification_count(text),
  app_internal.mark_notification_read(text, uuid),
  app_internal.mark_all_notifications_read(text),
  app_internal.hide_notification(text, uuid),
  app_internal.update_notification_preferences(text, uuid, bigint, boolean, boolean, integer, integer, jsonb),
  app_internal.m08_capsule_notices(),
  app_internal.m08_letter_notices(),
  app_internal.m08_surprise_notices()
FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.open_notification_target(text, uuid) TO ourspace_runtime;
  END IF;
END;
$runtime$;
