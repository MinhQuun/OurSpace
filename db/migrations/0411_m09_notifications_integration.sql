-- M09 Notifications integration with shared M10 Notification Center (P0-M09-06, D11–D13, DEC-07, OP-07).
-- Preserves 0395's exact M08 m08_capsule_ready exception while adding live M09 ACL rechecks.
-- Separates interaction commit from outbox notification dispatch (BR-M09-42).
-- Does NOT invent unapproved OP-07 minute thresholds: coalesces unread reaction alerts per (recipient, target, actor).

-- Helper: harden M07 fund ACL check so a fund inside an unreadable M07 space is never exposed.
CREATE FUNCTION app_internal.m09_target_extra_acl(p_actor uuid, p_module text, p_target_type text, p_target_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT CASE
    WHEN p_module = 'M07' AND p_target_type = 'fund' THEN NOT EXISTS (
      SELECT 1 FROM budget_savings.funds f
      WHERE f.id = p_target_id
        AND f.space_id IS NOT NULL
        AND NOT app_internal.m09_account_can_read_resource(p_actor, f.space_id)
    )
    ELSE true
  END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_target_extra_acl(uuid, text, text, uuid) FROM PUBLIC;

-- Check if an M09 notification is currently readable by the session actor (display-time & open-time recheck).
CREATE FUNCTION app_internal.m09_notification_visible(p_session_hash text, p_notification_id uuid)
RETURNS boolean
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_ref couple_interaction.notification_refs%ROWTYPE;
  v_res record;
  v_state text;
BEGIN
  IF v_actor IS NULL OR p_notification_id IS NULL THEN
    RETURN false;
  END IF;
  SELECT * INTO v_ref FROM couple_interaction.notification_refs
  WHERE notification_id = p_notification_id AND recipient_id = v_actor;
  IF NOT FOUND THEN
    RETURN false;
  END IF;
  IF NOT app_internal.m09_target_extra_acl(v_actor, v_ref.source_module, v_ref.target_type, v_ref.target_id) THEN
    RETURN false;
  END IF;
  SELECT * INTO v_res
  FROM app_internal.m09_resolve_target(p_session_hash, v_ref.source_module, v_ref.target_type, v_ref.target_id);
  IF NOT v_res.allowed_view THEN
    RETURN false;
  END IF;
  IF v_ref.comment_id IS NOT NULL THEN
    SELECT c.state INTO v_state FROM couple_interaction.comments c WHERE c.id = v_ref.comment_id;
    IF v_state IS DISTINCT FROM 'active' THEN
      RETURN false;
    END IF;
  END IF;
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_notification_visible(text, uuid) FROM PUBLIC;

-- Update shared M10 notification read/count RPCs, keeping 0395's exact M08 branch verbatim.
CREATE OR REPLACE FUNCTION app_internal.read_notifications(p_session_hash text, p_limit integer DEFAULT 50, p_include_read boolean DEFAULT true)
RETURNS TABLE(id uuid, notification_type text, space_id uuid, source_module text, source_id uuid, title_key text, body_key text, link_href text, priority text, is_essential boolean, read_at timestamptz, created_at timestamptz)
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $fn$
  SELECT n.id, n.notification_type, n.space_id, n.source_module, n.source_id, n.title_key, n.body_key, n.link_href, n.priority, n.is_essential, n.read_at, n.created_at
  FROM account_platform.notifications n
  WHERE n.recipient_id = app_internal.session_actor(p_session_hash)
    AND n.hidden_at IS NULL
    AND (p_include_read OR n.read_at IS NULL)
    AND (n.expires_at IS NULL OR n.expires_at > now())
    AND (
      (n.source_module IS NULL AND n.source_id IS NULL)
      OR CASE
        WHEN n.source_module = 'M08' AND n.notification_type = 'm08_capsule_ready' THEN
          n.source_id IS NOT NULL AND n.space_id = app_internal.m08_capsule_space(n.source_id)
          AND n.dedup_key = 'm08:capsule:' || n.source_id AND n.link_href = '/special-moments/capsules/' || n.source_id
          AND EXISTS (SELECT FROM app_internal.available_time_capsules(p_session_hash, n.source_id))
        WHEN n.source_module = 'M09' THEN
          app_internal.m09_notification_visible(p_session_hash, n.id)
        ELSE app_internal.can_read_resource(p_session_hash, n.source_id)
      END
    )
  ORDER BY n.created_at DESC, n.id DESC
  LIMIT GREATEST(1, LEAST(coalesce(p_limit, 50), 100));
$fn$;

CREATE OR REPLACE FUNCTION app_internal.unread_notification_count(p_session_hash text)
RETURNS bigint LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $fn$
  SELECT count(*) FROM account_platform.notifications n
  WHERE n.recipient_id = app_internal.session_actor(p_session_hash)
    AND n.hidden_at IS NULL AND n.read_at IS NULL
    AND (n.expires_at IS NULL OR n.expires_at > now())
    AND (
      (n.source_module IS NULL AND n.source_id IS NULL)
      OR CASE
        WHEN n.source_module = 'M08' AND n.notification_type = 'm08_capsule_ready' THEN
          n.source_id IS NOT NULL AND n.space_id = app_internal.m08_capsule_space(n.source_id)
          AND n.dedup_key = 'm08:capsule:' || n.source_id AND n.link_href = '/special-moments/capsules/' || n.source_id
          AND EXISTS (SELECT FROM app_internal.available_time_capsules(p_session_hash, n.source_id))
        WHEN n.source_module = 'M09' THEN
          app_internal.m09_notification_visible(p_session_hash, n.id)
        ELSE app_internal.can_read_resource(p_session_hash, n.source_id)
      END
    );
$fn$;

REVOKE ALL ON FUNCTION app_internal.read_notifications(text, integer, boolean),
  app_internal.unread_notification_count(text) FROM PUBLIC;

-- Evaluate Quiet Hours per account timezone (DEC-07.A2/A5).
CREATE FUNCTION app_internal.m09_is_quiet_hours(p_account_id uuid, p_at timestamptz)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_prefs account_platform.notification_preferences%ROWTYPE;
  v_tz text;
  v_local time;
  v_mins integer;
BEGIN
  SELECT * INTO v_prefs FROM account_platform.notification_preferences WHERE account_id = p_account_id;
  IF NOT FOUND OR NOT v_prefs.quiet_hours_enabled THEN
    RETURN false;
  END IF;
  SELECT timezone INTO v_tz FROM account_platform.personal_preferences WHERE user_id = p_account_id;
  v_tz := coalesce(NULLIF(btrim(v_tz), ''), 'Asia/Ho_Chi_Minh');
  v_local := (p_at AT TIME ZONE v_tz)::time;
  v_mins := extract(hour FROM v_local)::integer * 60 + extract(minute FROM v_local)::integer;
  IF v_prefs.quiet_start_minutes = v_prefs.quiet_end_minutes THEN
    RETURN false;
  ELSIF v_prefs.quiet_start_minutes < v_prefs.quiet_end_minutes THEN
    RETURN v_mins >= v_prefs.quiet_start_minutes AND v_mins < v_prefs.quiet_end_minutes;
  ELSE
    -- Overnight window (e.g. 22:00 -> 06:00).
    RETURN v_mins >= v_prefs.quiet_start_minutes OR v_mins < v_prefs.quiet_end_minutes;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_is_quiet_hours(uuid, timestamptz) FROM PUBLIC;

-- Process pending M09 outbox events into shared M10 notifications.
-- Safe against retries, enforces preferences/Quiet Hours, coalesces unread reactions per (recipient,target,actor),
-- NEVER stores private titles/snippets/amounts/receipts, NEVER alters source business state.
CREATE FUNCTION app_internal.m09_dispatch_notifications(p_limit integer DEFAULT 100)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_lim integer := GREATEST(1, LEAST(coalesce(p_limit, 100), 200));
  v_ev app_internal.outbox%ROWTYPE;
  v_now timestamptz := app_internal.m09_now();
  v_processed integer := 0;
  v_ae couple_interaction.activity_events%ROWTYPE;
  v_comment couple_interaction.comments%ROWTYPE;
  v_parent couple_interaction.comments%ROWTYPE;
  v_src_mod text;
  v_tgt_type text;
  v_tgt_id uuid;
  v_comment_id uuid;
  v_reaction_type text;
  v_category text;
  v_title_key text;
  v_body_key text;
  v_priority text;
  v_actor_res record;
  v_rec_res record;
  v_recipient uuid;
  v_enabled boolean;
  v_type_enabled boolean;
  v_quiet boolean;
  v_existing_notif uuid;
  v_notif_id uuid;
  v_space uuid;
  v_dedup text;
BEGIN
  FOR v_ev IN
    SELECT * FROM app_internal.outbox
    WHERE source_module = 'M09'
      AND completed_at IS NULL
      AND available_at <= v_now
    ORDER BY created_at ASC, event_id ASC
    LIMIT v_lim
    FOR UPDATE SKIP LOCKED
  LOOP
    v_src_mod := NULL;
    v_tgt_type := NULL;
    v_tgt_id := NULL;
    v_comment_id := NULL;
    v_reaction_type := NULL;
    v_recipient := NULL;
    v_category := NULL;

    IF v_ev.event_type IN ('m09.reaction.set', 'm09.reaction.removed') THEN
      SELECT * INTO v_ae FROM couple_interaction.activity_events WHERE id = v_ev.source_id;
      IF FOUND THEN
        v_src_mod := v_ae.source_module;
        v_tgt_type := v_ae.target_type;
        v_tgt_id := v_ae.target_id;
        v_reaction_type := v_ae.reaction_type;
        v_category := 'm09_reaction';
        v_title_key := 'm09.reaction.new';
        SELECT * INTO v_actor_res FROM app_internal.m09_resolve_target_for_account(v_ev.actor_id, NULL, v_src_mod, v_tgt_type, v_tgt_id);
        IF v_actor_res.owner_id IS NOT NULL AND v_actor_res.owner_id <> v_ev.actor_id THEN
          v_recipient := v_actor_res.owner_id;
        ELSE
          v_recipient := app_internal.m09_active_partner(v_ev.actor_id);
        END IF;
      END IF;
    ELSIF v_ev.event_type IN ('m09.comment.created', 'm09.reply.created', 'm09.mention.created') THEN
      SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = v_ev.source_id;
      IF FOUND AND v_comment.state = 'active' THEN
        v_src_mod := v_comment.source_module;
        v_tgt_type := v_comment.target_type;
        v_tgt_id := v_comment.target_id;
        v_comment_id := v_comment.id;
        IF v_ev.event_type = 'm09.mention.created' THEN
          v_category := 'm09_mention';
          v_title_key := 'm09.mention.new';
          SELECT m.mentioned_account_id INTO v_recipient
          FROM couple_interaction.comment_mentions m
          WHERE m.comment_id = v_comment.id
            AND m.comment_version = v_ev.source_revision
            AND m.notified_at IS NULL
          LIMIT 1;
        ELSIF v_ev.event_type = 'm09.reply.created' THEN
          v_category := 'm09_reply';
          v_title_key := 'm09.reply.new';
          SELECT * INTO v_parent FROM couple_interaction.comments WHERE id = v_comment.reply_to_comment_id;
          IF FOUND AND v_parent.author_id <> v_ev.actor_id THEN
            v_recipient := v_parent.author_id;
          ELSE
            v_recipient := app_internal.m09_active_partner(v_ev.actor_id);
          END IF;
        ELSE
          v_category := 'm09_comment';
          v_title_key := 'm09.comment.new';
          SELECT * INTO v_actor_res FROM app_internal.m09_resolve_target_for_account(v_ev.actor_id, NULL, v_src_mod, v_tgt_type, v_tgt_id);
          IF v_actor_res.owner_id IS NOT NULL AND v_actor_res.owner_id <> v_ev.actor_id THEN
            v_recipient := v_actor_res.owner_id;
          ELSE
            v_recipient := app_internal.m09_active_partner(v_ev.actor_id);
          END IF;
        END IF;
      END IF;
    END IF;

    -- Deliver only if target resolved, recipient is not self, and recipient currently passes live ACL + preferences.
    IF v_src_mod IS NOT NULL AND v_recipient IS NOT NULL AND v_recipient <> v_ev.actor_id THEN
      SELECT * INTO v_rec_res
      FROM app_internal.m09_resolve_target_for_account(v_recipient, NULL, v_src_mod, v_tgt_type, v_tgt_id);

      IF v_rec_res.allowed_view AND app_internal.m09_target_extra_acl(v_recipient, v_src_mod, v_tgt_type, v_tgt_id) THEN
        IF v_ev.event_type = 'm09.reaction.removed' THEN
          -- If reaction was removed before the alert was read, hide the unread alert.
          UPDATE account_platform.notifications n
          SET hidden_at = v_now
          FROM couple_interaction.notification_refs nr
          WHERE nr.notification_id = n.id
            AND nr.recipient_id = v_recipient
            AND nr.source_module = v_src_mod
            AND nr.target_type = v_tgt_type
            AND nr.target_id = v_tgt_id
            AND nr.actor_id = v_ev.actor_id
            AND nr.category = 'm09_reaction'
            AND n.read_at IS NULL
            AND n.hidden_at IS NULL;
        ELSE
          SELECT coalesce(p.enabled, true),
                 coalesce((p.type_preferences ->> v_category)::boolean, true)
          INTO v_enabled, v_type_enabled
          FROM (SELECT 1) one
          LEFT JOIN account_platform.notification_preferences p ON p.account_id = v_recipient;

          IF coalesce(v_enabled, true) AND coalesce(v_type_enabled, true) THEN
            v_quiet := app_internal.m09_is_quiet_hours(v_recipient, v_now);
            v_priority := CASE WHEN v_quiet OR v_category = 'm09_reaction' THEN 'low' ELSE 'normal' END;
            v_body_key := CASE WHEN v_quiet THEN 'm09.quiet' ELSE 'm09.safe' END;

            SELECT m.space_id INTO v_space
            FROM account_platform.couple_memberships m
            JOIN account_platform.couple_spaces s ON s.id = m.space_id AND s.state = 'active'
            WHERE m.account_id = v_recipient
            LIMIT 1;

            IF v_category = 'm09_reaction' THEN
              -- Coalesce rapid reaction changes into one unread notification (QA-11, DEC-07.A3).
              SELECT nr.notification_id INTO v_existing_notif
              FROM couple_interaction.notification_refs nr
              JOIN account_platform.notifications n ON n.id = nr.notification_id
              WHERE nr.recipient_id = v_recipient
                AND nr.source_module = v_src_mod
                AND nr.target_type = v_tgt_type
                AND nr.target_id = v_tgt_id
                AND nr.actor_id = v_ev.actor_id
                AND nr.category = 'm09_reaction'
                AND n.read_at IS NULL
                AND n.hidden_at IS NULL
              ORDER BY n.created_at DESC
              LIMIT 1;

              IF v_existing_notif IS NOT NULL THEN
                UPDATE account_platform.notifications
                SET created_at = v_now, priority = v_priority, body_key = v_body_key
                WHERE id = v_existing_notif;
                UPDATE couple_interaction.notification_refs
                SET reaction_type = v_reaction_type, event_id = v_ev.event_id
                WHERE notification_id = v_existing_notif;
              ELSE
                v_notif_id := gen_random_uuid();
                v_dedup := 'm09:reaction:' || v_ev.event_id::text;
                INSERT INTO account_platform.notifications(
                  id, recipient_id, space_id, notification_type, source_module, source_id,
                  title_key, body_key, link_href, priority, is_essential, created_at, dedup_key
                ) VALUES (
                  v_notif_id, v_recipient, v_space, v_category, 'M09', v_tgt_id,
                  v_title_key, v_body_key, '/interactions/open/' || v_notif_id::text,
                  v_priority, false, v_now, v_dedup
                ) ON CONFLICT (recipient_id, dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;

                IF FOUND THEN
                  INSERT INTO couple_interaction.notification_refs(
                    event_id, notification_id, recipient_id, source_module, target_type, target_id,
                    comment_id, actor_id, reaction_type, category, created_at
                  ) VALUES (
                    v_ev.event_id, v_notif_id, v_recipient, v_src_mod, v_tgt_type, v_tgt_id,
                    NULL, v_ev.actor_id, v_reaction_type, v_category, v_now
                  );
                END IF;
              END IF;
            ELSE
              -- Comment / Reply / Mention: strict event-identity dedup.
              v_dedup := 'm09:' || v_category || ':' || v_ev.event_id::text;
              v_notif_id := gen_random_uuid();
              INSERT INTO account_platform.notifications(
                id, recipient_id, space_id, notification_type, source_module, source_id,
                title_key, body_key, link_href, priority, is_essential, created_at, dedup_key
              ) VALUES (
                v_notif_id, v_recipient, v_space, v_category, 'M09', v_tgt_id,
                v_title_key, v_body_key, '/interactions/open/' || v_notif_id::text,
                v_priority, false, v_now, v_dedup
              ) ON CONFLICT (recipient_id, dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;

              IF FOUND THEN
                INSERT INTO couple_interaction.notification_refs(
                  event_id, notification_id, recipient_id, source_module, target_type, target_id,
                  comment_id, actor_id, reaction_type, category, created_at
                ) VALUES (
                  v_ev.event_id, v_notif_id, v_recipient, v_src_mod, v_tgt_type, v_tgt_id,
                  v_comment_id, v_ev.actor_id, NULL, v_category, v_now
                );
              END IF;
              IF v_ev.event_type = 'm09.mention.created' THEN
                UPDATE couple_interaction.comment_mentions
                SET notified_at = v_now
                WHERE comment_id = v_comment_id AND mentioned_account_id = v_recipient AND notified_at IS NULL;
              END IF;
            END IF;
          END IF;
        END IF;
      END IF;
    END IF;

    UPDATE app_internal.outbox
    SET completed_at = v_now, attempts = attempts + 1
    WHERE event_id = v_ev.event_id;
    v_processed := v_processed + 1;
  END LOOP;

  RETURN v_processed;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_dispatch_notifications(integer) FROM PUBLIC;

-- Recheck live ACL when opening an M09 notification deep link (QA-12, QA-13).
-- Never marks M08 Letter/Capsule opened; returns safe unavailable payload if revoked/deleted/sealed.
CREATE FUNCTION app_internal.m09_resolve_notification_link(
  p_session_hash text,
  p_notification_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_ref couple_interaction.notification_refs%ROWTYPE;
  v_res record;
  v_state text;
BEGIN
  IF v_actor IS NULL OR p_notification_id IS NULL THEN
    RETURN jsonb_build_object('available', false);
  END IF;
  SELECT * INTO v_ref FROM couple_interaction.notification_refs
  WHERE notification_id = p_notification_id AND recipient_id = v_actor;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('available', false);
  END IF;
  IF NOT app_internal.m09_target_extra_acl(v_actor, v_ref.source_module, v_ref.target_type, v_ref.target_id) THEN
    RETURN jsonb_build_object('available', false);
  END IF;
  SELECT * INTO v_res
  FROM app_internal.m09_resolve_target(p_session_hash, v_ref.source_module, v_ref.target_type, v_ref.target_id);
  IF NOT v_res.allowed_view THEN
    RETURN jsonb_build_object('available', false);
  END IF;
  IF v_ref.comment_id IS NOT NULL THEN
    SELECT c.state INTO v_state FROM couple_interaction.comments c WHERE c.id = v_ref.comment_id;
    IF v_state IS DISTINCT FROM 'active' THEN
      RETURN jsonb_build_object('available', false);
    END IF;
  END IF;
  RETURN jsonb_build_object(
    'available', true,
    'href', v_res.link_href,
    'safeLabel', v_res.safe_label,
    'sourceModule', v_ref.source_module,
    'targetType', v_ref.target_type,
    'targetId', v_ref.target_id,
    'commentId', v_ref.comment_id,
    'category', v_ref.category
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_resolve_notification_link(text, uuid) FROM PUBLIC;
