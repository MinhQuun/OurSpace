-- Stage 13.02: Cross-module Frozen Space write guards, Partner contribution
-- retention, Space-scoped M07 reconciliation, and post-30-day Space closure.
-- Covers REV-0102, REV-0103, REV-0104, and the Space part of REV-0110.

-- ============================================================================
-- 1. REV-0102: M01 Partner contribution retention & M01/M05 Frozen guards
-- ============================================================================

CREATE FUNCTION app_internal.photobook_has_partner_contribution(
  p_book_id uuid,
  p_owner_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM photobooks.pages p
    WHERE p.book_id = p_book_id AND p.owner_id <> p_owner_id
  )
  OR EXISTS (
    SELECT 1 FROM photobooks.photobook_draft_revisions r
    WHERE r.book_id = p_book_id AND r.created_by <> p_owner_id
  )
  OR EXISTS (
    SELECT 1 FROM photobooks.photobook_publications pub
    WHERE pub.book_id = p_book_id AND pub.published_by <> p_owner_id
  )
  OR EXISTS (
    SELECT 1 FROM app_internal.audit_events ev
    WHERE ev.module = 'M01'
      AND ev.actor_id <> p_owner_id
      AND ev.resource_id IN (
        SELECT p_book_id
        UNION ALL
        SELECT p.id FROM photobooks.pages p WHERE p.book_id = p_book_id
      )
      AND ev.action NOT IN (
        'photobook.read', 'photobook.view', 'page.read', 'page.view',
        'photobook.pdf.export', 'photobook.export'
      )
  );
$$;
REVOKE ALL ON FUNCTION app_internal.photobook_has_partner_contribution(uuid, uuid) FROM PUBLIC;

-- Lock governing Space for any shared resource before mutating lifecycle/Trash.
-- Acquires account locks globally in ID order across all unrevoked grant spaces
-- to avoid cross-space ordering inversions and FOR SHARE -> FOR UPDATE upgrades.
CREATE FUNCTION app_internal.require_active_space_for_shared_resource(
  p_resource_id uuid,
  p_for_update boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_space uuid;
  v_state text;
BEGIN
  IF p_for_update THEN
    PERFORM 1 FROM account_platform.accounts a
    WHERE a.id IN (
      SELECT DISTINCT m.account_id
      FROM account_platform.resource_grants g
      JOIN account_platform.couple_memberships m ON m.space_id = g.space_id
      WHERE g.resource_id = p_resource_id AND g.revoked_at IS NULL
    )
    ORDER BY a.id
    FOR UPDATE OF a;
  ELSE
    PERFORM 1 FROM account_platform.accounts a
    WHERE a.id IN (
      SELECT DISTINCT m.account_id
      FROM account_platform.resource_grants g
      JOIN account_platform.couple_memberships m ON m.space_id = g.space_id
      WHERE g.resource_id = p_resource_id AND g.revoked_at IS NULL
    )
    ORDER BY a.id
    FOR SHARE OF a;
  END IF;

  FOR v_space IN
    SELECT DISTINCT g.space_id
    FROM account_platform.resource_grants g
    WHERE g.resource_id = p_resource_id AND g.revoked_at IS NULL
    ORDER BY g.space_id
  LOOP
    SELECT s.state INTO v_state
    FROM account_platform.couple_spaces s
    WHERE s.id = v_space
    FOR SHARE;
    IF v_state IS DISTINCT FROM 'active' THEN
      RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
    END IF;
  END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.require_active_space_for_shared_resource(uuid, boolean) FROM PUBLIC;

-- Update trash_item_purgeable (0414) to also retain Photobooks with Partner
-- contributions or unrevoked grants in a non-active Space (AC-M10-82, QA-30).
CREATE OR REPLACE FUNCTION app_internal.trash_item_purgeable(
  p_item_id uuid,
  p_source_module text,
  p_source_type text,
  p_source_id uuid,
  p_trashed_at timestamptz,
  p_expires_at timestamptz,
  p_checked_at timestamptz
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT greatest(p_expires_at, p_trashed_at + interval '720 hours') <= p_checked_at
    AND NOT (p_source_module = 'M02' AND p_source_type = 'media')
    AND NOT (p_source_module = 'M01' AND p_source_type = 'photobook' AND (
      EXISTS (
        SELECT 1 FROM app_internal.binary_objects o
        WHERE o.resource_id = p_source_id OR o.resource_id IN (
          SELECT p.id FROM photobooks.pages p WHERE p.book_id = p_source_id
        )
      )
      OR EXISTS (
        SELECT 1 FROM account_platform.trashed_items ti
        WHERE ti.id = p_item_id
          AND app_internal.photobook_has_partner_contribution(p_source_id, ti.owner_id)
      )
      OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE g.resource_id = p_source_id AND g.revoked_at IS NULL AND s.state <> 'active'
      )
    ))
    AND NOT (p_source_module = 'M04' AND p_source_type = 'trip'
      AND NOT app_internal.trip_trash_manifest_valid(p_item_id, p_source_id));
$$;

-- Guard M01 archive/trash and M05 trash against Frozen/non-active shared Spaces.
ALTER FUNCTION app_internal.set_photobook_archive(text, uuid, uuid, bigint, text, boolean)
  RENAME TO set_photobook_archive_0223;
CREATE FUNCTION app_internal.set_photobook_archive(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_version bigint,
  p_action text,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_prior app_internal.command_receipts%ROWTYPE;
  v_action text;
  v_fingerprint text;
BEGIN
  IF v_actor IS NOT NULL AND p_command IS NOT NULL AND p_book_id IS NOT NULL
     AND p_expected_version IS NOT NULL AND p_action IN ('archive', 'restore')
     AND p_confirmed IS TRUE THEN
    v_action := 'photobook.' || CASE WHEN p_action = 'archive' THEN 'archive' ELSE 'archive.restore' END;
    v_fingerprint := encode(sha256(convert_to(
      jsonb_build_array(p_book_id, p_expected_version, p_action, p_confirmed)::text, 'UTF8'
    )), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
      WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND AND v_prior.module = 'M01' AND v_prior.action = v_action AND v_prior.request_hash = v_fingerprint THEN
      RETURN v_prior.result_ref;
    END IF;
  END IF;
  IF p_book_id IS NOT NULL THEN
    PERFORM app_internal.require_active_space_for_shared_resource(p_book_id, true);
  END IF;
  RETURN app_internal.set_photobook_archive_0223(
    p_session_hash, p_command, p_book_id, p_expected_version, p_action, p_confirmed
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.set_photobook_archive_0223(text, uuid, uuid, bigint, text, boolean),
  app_internal.set_photobook_archive(text, uuid, uuid, bigint, text, boolean) FROM PUBLIC;

ALTER FUNCTION app_internal.trash_photobook(text, uuid, uuid, bigint, boolean)
  RENAME TO trash_photobook_0223;
CREATE FUNCTION app_internal.trash_photobook(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_version bigint,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
BEGIN
  IF v_actor IS NOT NULL AND p_command IS NOT NULL AND p_book_id IS NOT NULL
     AND p_expected_version IS NOT NULL AND p_confirmed IS TRUE THEN
    v_fingerprint := encode(sha256(convert_to(
      jsonb_build_array(p_book_id, p_expected_version, p_confirmed)::text, 'UTF8'
    )), 'hex');
    SELECT * INTO v_prior FROM app_internal.command_receipts
      WHERE actor_id = v_actor AND command_id = p_command;
    IF FOUND AND v_prior.module = 'M01' AND v_prior.action = 'photobook.trash' AND v_prior.request_hash = v_fingerprint THEN
      RETURN v_prior.result_ref;
    END IF;
  END IF;
  IF p_book_id IS NOT NULL THEN
    PERFORM app_internal.require_active_space_for_shared_resource(p_book_id, true);
  END IF;
  RETURN app_internal.trash_photobook_0223(
    p_session_hash, p_command, p_book_id, p_expected_version, p_confirmed
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.trash_photobook_0223(text, uuid, uuid, bigint, boolean),
  app_internal.trash_photobook(text, uuid, uuid, bigint, boolean) FROM PUBLIC;

ALTER FUNCTION app_internal.trash_calendar_event(text, uuid, uuid, bigint, text, boolean)
  RENAME TO trash_calendar_event_0299;
CREATE FUNCTION app_internal.trash_calendar_event(
  p_hash text,
  p_command uuid,
  p_event uuid,
  p_expected_version bigint,
  p_scope text,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF p_event IS NOT NULL THEN
    PERFORM app_internal.require_active_space_for_shared_resource(p_event, false);
  END IF;
  RETURN app_internal.trash_calendar_event_0299(
    p_hash, p_command, p_event, p_expected_version, p_scope, p_confirmed
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.trash_calendar_event_0299(text, uuid, uuid, bigint, text, boolean),
  app_internal.trash_calendar_event(text, uuid, uuid, bigint, text, boolean) FROM PUBLIC;

-- Enforce Partner-contribution & non-active-Space retention inside photobook purge trigger.
CREATE FUNCTION app_internal.guard_photobook_purge_contributions()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF OLD.source_module = 'M01' AND OLD.source_type = 'photobook' AND NEW.state = 'purged' THEN
    IF app_internal.photobook_has_partner_contribution(OLD.source_id, OLD.owner_id) THEN
      RAISE EXCEPTION 'photobook retains partner contributions' USING ERRCODE = '23505';
    END IF;
    IF EXISTS (
      SELECT 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id
      WHERE g.resource_id = OLD.source_id AND g.revoked_at IS NULL AND s.state <> 'active'
    ) THEN
      RAISE EXCEPTION 'photobook retained in inactive space' USING ERRCODE = '23505';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.guard_photobook_purge_contributions() FROM PUBLIC;

CREATE TRIGGER account_photobook_purge_contributions
  BEFORE UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (OLD.source_module = 'M01' AND OLD.source_type = 'photobook' AND NEW.state = 'purged')
  EXECUTE FUNCTION app_internal.guard_photobook_purge_contributions();

-- ============================================================================
-- 2. REV-0103: M08 owner shared-item Frozen guard & M09 Space-bound locks
-- ============================================================================

CREATE OR REPLACE FUNCTION app_internal.m08_lock_access(p_session text, p_id uuid, p_edit boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(p_session);
  creator uuid;
  pair uuid;
  res_kind text;
  shared_space uuid;
BEGIN
  SELECT owner_id, kind INTO creator, res_kind FROM account_platform.resources
    WHERE id = p_id AND module = 'M08' AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND OR actor IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE = '42501'; END IF;
  IF creator <> actor THEN
    SELECT g.space_id INTO pair FROM account_platform.resource_grants g
      WHERE g.resource_id = p_id AND g.grantee_id = actor AND g.revoked_at IS NULL
        AND (g.role = 'editor' OR (NOT p_edit AND g.role IN ('viewer', 'commenter')))
      ORDER BY g.id LIMIT 1 FOR SHARE;
    IF NOT FOUND OR NOT app_internal.m08_lock_pair(pair) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
  ELSE
    -- Owner mutating a shared M08 item (including perspectives/collection links)
    -- must also be blocked once its governing Space is Frozen.
    SELECT g.space_id INTO shared_space FROM account_platform.resource_grants g
      WHERE g.resource_id = p_id AND g.revoked_at IS NULL
      ORDER BY g.granted_at DESC LIMIT 1 FOR SHARE;
    IF shared_space IS NULL THEN
      IF res_kind = 'moment' THEN
        SELECT m.space_id INTO shared_space FROM special_moments.moments m WHERE m.id = p_id;
      ELSIF res_kind = 'collection' THEN
        SELECT c.space_id INTO shared_space FROM special_moments.collections c WHERE c.id = p_id;
      ELSIF res_kind = 'milestone' THEN
        SELECT ms.space_id INTO shared_space FROM special_moments.milestones ms WHERE ms.id = p_id;
      END IF;
    END IF;
    IF shared_space IS NOT NULL AND NOT app_internal.m08_lock_pair(shared_space) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
  END IF;
  IF NOT app_internal.can_read_resource(p_session, p_id)
      OR (p_edit AND NOT app_internal.m08_can_edit(p_session, p_id)) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m08_lock_access(text, uuid, boolean) FROM PUBLIC;

-- Exact governing-Space check for M09 targets. Never substitutes a newer
-- Reconnect Space for an item bound to a Frozen/prior Space.
CREATE FUNCTION app_internal.m09_resource_space_active(
  p_actor uuid,
  p_owner uuid,
  p_module text,
  p_target_type text,
  p_target_id uuid,
  p_lock boolean DEFAULT false
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_acl_res_id uuid := p_target_id;
  v_space_id uuid := NULL;
  v_state text;
  v_active_members integer;
BEGIN
  IF p_actor IS NULL OR p_owner IS NULL OR p_target_id IS NULL THEN
    RETURN false;
  END IF;

  IF p_module = 'M01' AND p_target_type = 'page' THEN
    SELECT p.book_id INTO v_acl_res_id FROM photobooks.pages p WHERE p.id = p_target_id;
    IF v_acl_res_id IS NULL THEN RETURN false; END IF;
  ELSIF p_module = 'M06' AND p_target_type = 'achievement' THEN
    SELECT coalesce(a.goal_id, a.wish_id) INTO v_acl_res_id FROM bucket_list.achievements a WHERE a.id = p_target_id;
    IF v_acl_res_id IS NULL THEN RETURN false; END IF;
  END IF;

  IF p_module = 'M08' AND p_target_type = 'letter' THEN
    SELECT l.space_id INTO v_space_id FROM special_moments.love_letters l WHERE l.id = p_target_id;
  ELSIF p_module = 'M08' AND p_target_type = 'surprise' THEN
    SELECT s.space_id INTO v_space_id FROM special_moments.secret_surprises s WHERE s.id = p_target_id;
  ELSIF p_module = 'M08' AND p_target_type = 'time_capsule' THEN
    SELECT c.space_id INTO v_space_id FROM special_moments.time_capsules c WHERE c.id = p_target_id;
  ELSIF p_module = 'M08' AND p_target_type = 'moment' THEN
    SELECT m.space_id INTO v_space_id FROM special_moments.moments m WHERE m.id = p_target_id;
  ELSIF p_module = 'M08' AND p_target_type = 'milestone' THEN
    SELECT ms.space_id INTO v_space_id FROM special_moments.milestones ms WHERE ms.id = p_target_id;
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
    RETURN false;
  END IF;

  SELECT count(*) INTO v_active_members
  FROM account_platform.couple_memberships m
  JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
  WHERE m.space_id = v_space_id;

  RETURN v_active_members = 2;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_resource_space_active(uuid, uuid, text, text, uuid, boolean) FROM PUBLIC;

-- Wrap m09_resolve_target_for_account (0413) so interaction/manage flags are
-- strictly gated by the resource's actual governing Space state.
ALTER FUNCTION app_internal.m09_resolve_target_for_account(uuid, text, text, text, uuid)
  RENAME TO m09_resolve_target_for_account_0413;
CREATE FUNCTION app_internal.m09_resolve_target_for_account(
  p_actor uuid,
  p_session_hash text,
  p_module text,
  p_target_type text,
  p_target_id uuid
)
RETURNS TABLE(
  allowed_view boolean,
  source_can_react boolean,
  source_can_comment boolean,
  can_react boolean,
  can_comment boolean,
  can_manage_settings boolean,
  owner_id uuid,
  target_state text,
  safe_label text,
  link_href text,
  mode text,
  mode_version bigint,
  grant_role text,
  has_explicit_capability boolean,
  space_active boolean
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_row record;
  v_active boolean;
BEGIN
  SELECT * INTO v_row
  FROM app_internal.m09_resolve_target_for_account_0413(
    p_actor, p_session_hash, p_module, p_target_type, p_target_id
  );
  IF NOT FOUND THEN
    RETURN QUERY SELECT
      false, false, false, false, false, false,
      NULL::uuid, NULL::text, NULL::text, NULL::text,
      NULL::text, NULL::bigint, NULL::text, false, false;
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
    p_actor, v_row.owner_id, p_module, p_target_type, p_target_id, false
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
REVOKE ALL ON FUNCTION app_internal.m09_resolve_target_for_account_0413(uuid, text, text, text, uuid),
  app_internal.m09_resolve_target_for_account(uuid, text, text, text, uuid) FROM PUBLIC;

-- Helper used by M09 write wrappers to serialize with concurrent Disconnect.
CREATE FUNCTION app_internal.m09_lock_target_space(
  p_session_hash text,
  p_module text,
  p_target_type text,
  p_target_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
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
    v_actor, v_res.owner_id, p_module, p_target_type, p_target_id, true
  ) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_lock_target_space(text, text, text, uuid) FROM PUBLIC;

ALTER FUNCTION app_internal.m09_set_reaction(text, uuid, text, text, uuid, text)
  RENAME TO m09_set_reaction_0408;
CREATE FUNCTION app_internal.m09_set_reaction(
  p_session_hash text, p_command uuid, p_module text, p_target_type text,
  p_target_id uuid, p_reaction_type text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  PERFORM app_internal.m09_lock_target_space(p_session_hash, p_module, p_target_type, p_target_id);
  RETURN app_internal.m09_set_reaction_0408(p_session_hash, p_command, p_module, p_target_type, p_target_id, p_reaction_type);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_set_reaction_0408(text, uuid, text, text, uuid, text),
  app_internal.m09_set_reaction(text, uuid, text, text, uuid, text) FROM PUBLIC;

ALTER FUNCTION app_internal.m09_create_comment(text, uuid, text, text, uuid, text, uuid, uuid[])
  RENAME TO m09_create_comment_0409;
CREATE FUNCTION app_internal.m09_create_comment(
  p_session_hash text, p_command uuid, p_module text, p_target_type text,
  p_target_id uuid, p_body text, p_reply_to_comment_id uuid, p_mentioned_account_ids uuid[]
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  PERFORM app_internal.m09_lock_target_space(p_session_hash, p_module, p_target_type, p_target_id);
  RETURN app_internal.m09_create_comment_0409(
    p_session_hash, p_command, p_module, p_target_type, p_target_id,
    p_body, p_reply_to_comment_id, p_mentioned_account_ids
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_create_comment_0409(text, uuid, text, text, uuid, text, uuid, uuid[]),
  app_internal.m09_create_comment(text, uuid, text, text, uuid, text, uuid, uuid[]) FROM PUBLIC;

ALTER FUNCTION app_internal.m09_edit_comment(text, uuid, uuid, bigint, text, uuid[])
  RENAME TO m09_edit_comment_0409;
CREATE FUNCTION app_internal.m09_edit_comment(
  p_session_hash text, p_command uuid, p_comment_id uuid, p_expected_version bigint,
  p_new_body text, p_mentioned_account_ids uuid[]
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE v_c couple_interaction.comments%ROWTYPE;
BEGIN
  SELECT * INTO v_c FROM couple_interaction.comments WHERE id = p_comment_id;
  IF FOUND THEN
    PERFORM app_internal.m09_lock_target_space(p_session_hash, v_c.source_module, v_c.target_type, v_c.target_id);
  END IF;
  RETURN app_internal.m09_edit_comment_0409(
    p_session_hash, p_command, p_comment_id, p_expected_version, p_new_body, p_mentioned_account_ids
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_edit_comment_0409(text, uuid, uuid, bigint, text, uuid[]),
  app_internal.m09_edit_comment(text, uuid, uuid, bigint, text, uuid[]) FROM PUBLIC;

ALTER FUNCTION app_internal.m09_delete_comment(text, uuid, uuid, bigint)
  RENAME TO m09_delete_comment_0413;
CREATE FUNCTION app_internal.m09_delete_comment(
  p_session_hash text, p_command uuid, p_comment_id uuid, p_expected_version bigint
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE v_c couple_interaction.comments%ROWTYPE;
BEGIN
  SELECT * INTO v_c FROM couple_interaction.comments WHERE id = p_comment_id;
  IF FOUND THEN
    PERFORM app_internal.m09_lock_target_space(p_session_hash, v_c.source_module, v_c.target_type, v_c.target_id);
  END IF;
  RETURN app_internal.m09_delete_comment_0413(p_session_hash, p_command, p_comment_id, p_expected_version);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_delete_comment_0413(text, uuid, uuid, bigint),
  app_internal.m09_delete_comment(text, uuid, uuid, bigint) FROM PUBLIC;

ALTER FUNCTION app_internal.m09_set_target_mode(text, uuid, text, text, uuid, text, bigint)
  RENAME TO m09_set_target_mode_0407;
CREATE FUNCTION app_internal.m09_set_target_mode(
  p_session_hash text, p_command uuid, p_module text, p_target_type text,
  p_target_id uuid, p_mode text, p_expected_version bigint
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  PERFORM app_internal.m09_lock_target_space(p_session_hash, p_module, p_target_type, p_target_id);
  RETURN app_internal.m09_set_target_mode_0407(
    p_session_hash, p_command, p_module, p_target_type, p_target_id, p_mode, p_expected_version
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_set_target_mode_0407(text, uuid, text, text, uuid, text, bigint),
  app_internal.m09_set_target_mode(text, uuid, text, text, uuid, text, bigint) FROM PUBLIC;

ALTER FUNCTION app_internal.m09_set_source_capability(text, uuid, text, text, uuid, uuid, boolean, boolean, bigint)
  RENAME TO m09_set_source_capability_0407;
CREATE FUNCTION app_internal.m09_set_source_capability(
  p_session_hash text, p_command uuid, p_module text, p_target_type text,
  p_target_id uuid, p_grantee_id uuid, p_can_react boolean, p_can_comment boolean, p_expected_version bigint
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  PERFORM app_internal.m09_lock_target_space(p_session_hash, p_module, p_target_type, p_target_id);
  RETURN app_internal.m09_set_source_capability_0407(
    p_session_hash, p_command, p_module, p_target_type, p_target_id,
    p_grantee_id, p_can_react, p_can_comment, p_expected_version
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_set_source_capability_0407(text, uuid, text, text, uuid, uuid, boolean, boolean, bigint),
  app_internal.m09_set_source_capability(text, uuid, text, text, uuid, uuid, boolean, boolean, bigint) FROM PUBLIC;

-- ============================================================================
-- 3. REV-0104: Space-scoped M07 balances & legacy settlement reconciliation
-- ============================================================================

CREATE FUNCTION budget_savings.compute_balances_for_space(h text, p_space_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  partner uuid;
  curr text;
  currencies jsonb := '[]'::jsonb;
  lines jsonb;
  confirmed_in numeric;
  confirmed_out numeric;
  pending_in numeric;
  pending_out numeric;
  obligations_in numeric;
  obligations_out numeric;
  net_val numeric;
  scale integer;
  e_rec record;
  excess_a numeric;
BEGIN
  IF actor IS NULL OR p_space_id IS NULL THEN RETURN '[]'::jsonb; END IF;
  SELECT pm.account_id INTO partner
    FROM account_platform.couple_memberships am
    JOIN account_platform.couple_spaces cs ON cs.id = am.space_id
    JOIN account_platform.couple_memberships pm ON pm.space_id = cs.id AND pm.account_id <> actor
    WHERE am.account_id = actor AND cs.id = p_space_id
    LIMIT 1;
  IF partner IS NULL THEN RETURN '[]'::jsonb; END IF;

  FOR curr IN
    SELECT DISTINCT c FROM (
      SELECT e.currency AS c FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id = e.id
        WHERE r.deleted_at IS NULL AND e.status = 'confirmed' AND budget_savings.debt_visible(h, e.id, p_space_id)
          AND (EXISTS (SELECT 1 FROM budget_savings.expense_allocations al WHERE al.expense_id = e.id AND al.account_id = partner)
               OR EXISTS (SELECT 1 FROM budget_savings.expense_payments p WHERE p.expense_id = e.id AND p.payer_id = partner))
      UNION
      SELECT s.currency FROM budget_savings.settlements s
        WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s)
    ) q ORDER BY c
  LOOP
    scale := budget_savings.currency_scale(curr);
    lines := '[]'::jsonb;
    obligations_in := 0;
    obligations_out := 0;

    FOR e_rec IN
      SELECT e.id, e.title, e.spent_on, e.amount
      FROM budget_savings.expenses e
      JOIN account_platform.resources r ON r.id = e.id
      WHERE r.deleted_at IS NULL AND e.status = 'confirmed' AND e.currency = curr
        AND budget_savings.debt_visible(h, e.id, p_space_id)
        AND (EXISTS (SELECT 1 FROM budget_savings.expense_allocations al WHERE al.expense_id = e.id AND al.account_id = partner)
             OR EXISTS (SELECT 1 FROM budget_savings.expense_payments p WHERE p.expense_id = e.id AND p.payer_id = partner))
      ORDER BY e.spent_on, e.id
    LOOP
      excess_a := budget_savings.expense_position(e_rec.id, actor);
      IF excess_a > 0 THEN
        obligations_in := obligations_in + excess_a;
        lines := lines || jsonb_build_object(
          'expenseId', e_rec.id, 'title', e_rec.title, 'spentOn', e_rec.spent_on,
          'direction', 'partner_owes_me', 'amount', round(excess_a, scale)::text,
          'remaining', round(budget_savings.expense_remaining(e_rec.id, actor, p_space_id), scale)::text,
          'netExpense', round(budget_savings.expense_net_amount(e_rec.id), scale)::text
        );
      ELSIF excess_a < 0 THEN
        obligations_out := obligations_out + (-excess_a);
        lines := lines || jsonb_build_object(
          'expenseId', e_rec.id, 'title', e_rec.title, 'spentOn', e_rec.spent_on,
          'direction', 'i_owe_partner', 'amount', round(-excess_a, scale)::text,
          'remaining', round(budget_savings.expense_remaining(e_rec.id, actor, p_space_id), scale)::text,
          'netExpense', round(budget_savings.expense_net_amount(e_rec.id), scale)::text
        );
      END IF;
    END LOOP;

    SELECT coalesce(sum(s.amount), 0) INTO confirmed_in FROM budget_savings.settlements s
      WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s) AND s.currency = curr AND s.status = 'confirmed' AND s.sender_id = partner AND s.receiver_id = actor;
    SELECT coalesce(sum(s.amount), 0) INTO confirmed_out FROM budget_savings.settlements s
      WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s) AND s.currency = curr AND s.status = 'confirmed' AND s.sender_id = actor AND s.receiver_id = partner;
    SELECT coalesce(sum(s.amount), 0) INTO pending_in FROM budget_savings.settlements s
      WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s) AND s.currency = curr AND s.status = 'pending' AND s.sender_id = partner AND s.receiver_id = actor;
    SELECT coalesce(sum(s.amount), 0) INTO pending_out FROM budget_savings.settlements s
      WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s) AND s.currency = curr AND s.status = 'pending' AND s.sender_id = actor AND s.receiver_id = partner;

    net_val := (obligations_in - obligations_out) - (confirmed_in - confirmed_out);

    currencies := currencies || jsonb_build_object(
      'spaceId', p_space_id,
      'currency', curr,
      'obligationsIn', round(obligations_in, scale)::text,
      'obligationsOut', round(obligations_out, scale)::text,
      'settlementsConfirmedIn', round(confirmed_in, scale)::text,
      'settlementsConfirmedOut', round(confirmed_out, scale)::text,
      'settlementsPendingIn', round(pending_in, scale)::text,
      'settlementsPendingOut', round(pending_out, scale)::text,
      'net', round(net_val, scale)::text,
      'direction', CASE WHEN net_val > 0 THEN 'partner_owes_me' WHEN net_val < 0 THEN 'i_owe_partner' ELSE 'settled' END,
      'lines', lines
    );
  END LOOP;
  RETURN currencies;
END;
$$;
REVOKE ALL ON FUNCTION budget_savings.compute_balances_for_space(text, uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION budget_savings.compute_balances(h text)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  pair_id uuid;
BEGIN
  IF actor IS NULL THEN RETURN '[]'::jsonb; END IF;
  SELECT cs.id INTO pair_id
    FROM account_platform.couple_memberships am
    JOIN account_platform.couple_spaces cs ON cs.id = am.space_id
    WHERE am.account_id = actor
    ORDER BY (cs.state = 'active') DESC, cs.created_at DESC
    LIMIT 1;
  IF pair_id IS NULL THEN RETURN '[]'::jsonb; END IF;
  RETURN budget_savings.compute_balances_for_space(h, pair_id);
END;
$$;
REVOKE ALL ON FUNCTION budget_savings.compute_balances(text) FROM PUBLIC;

-- Bind expense-linked settlements to the expense's actual grant Space and
-- check outstanding balance strictly within s.space_id (DEC-03, QA-27).
CREATE OR REPLACE FUNCTION budget_savings.change_settlement(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  op text := q->>'op';
  previous budget_savings.settlements;
  s budget_savings.settlements;
  target uuid;
  outstanding numeric;
  exp_ref uuid := nullif(q->>'expenseId', '')::uuid;
  expense_space uuid;
  receiver uuid;
  curr text;
  amt numeric;
  dt date;
  is_legacy boolean := false;
BEGIN
  IF op = 'settlement.create' THEN
    IF btrim(q->>'method') = 'cross_currency' OR q ?| ARRAY['fxRate', 'receivedCurrency', 'receivedAmount'] THEN
      RAISE EXCEPTION 'invalid method' USING ERRCODE = '22023';
    END IF;
    -- M07-NEW-05: Lock expense resource BEFORE inserting a settlement row.
    IF exp_ref IS NOT NULL THEN
      PERFORM 1 FROM account_platform.resources
        WHERE id = exp_ref AND module = 'M07' AND kind = 'expense' AND deleted_at IS NULL
        FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
      SELECT g.space_id INTO expense_space
      FROM account_platform.resource_grants g
      WHERE g.resource_id = exp_ref AND g.revoked_at IS NULL
      ORDER BY g.granted_at DESC
      LIMIT 1;
    END IF;
    IF expense_space IS NOT NULL THEN
      receiver := (q->>'receiverId')::uuid;
      curr := q->>'currency';
      amt := budget_savings.amount(q->'amount', curr);
      dt := coalesce((q->>'settledOn')::date, current_date);
      IF receiver IS NULL OR receiver = actor OR amt <= 0 THEN
        RAISE EXCEPTION 'invalid settlement' USING ERRCODE = '22023';
      END IF;
      IF NOT EXISTS (
        SELECT 1 FROM account_platform.couple_memberships am
        JOIN account_platform.couple_memberships pm ON pm.space_id = am.space_id AND pm.account_id = receiver
        WHERE am.space_id = expense_space AND am.account_id = actor
      ) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
      END IF;
      SELECT (e.status = 'confirmed' AND e.confirmed_at IS NOT NULL) INTO is_legacy
        FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id = e.id
        WHERE e.id = exp_ref AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, exp_ref);
      IF NOT coalesce(is_legacy, false) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
      END IF;
      -- Lock order matches disconnect_space / finalize_expired_space:
      -- check_space_policy locks accounts ORDER BY id FOR SHARE before couple_spaces FOR UPDATE.
      PERFORM budget_savings.check_space_policy(expense_space, is_legacy);
      PERFORM 1 FROM account_platform.resource_grants WHERE resource_id = exp_ref AND revoked_at IS NULL FOR SHARE;
      target := gen_random_uuid();
      INSERT INTO budget_savings.settlements(
        id, sender_id, receiver_id, amount, currency, settled_on, method, note, expense_id, space_id, status
      ) VALUES (
        target, actor, receiver, amt, curr, dt,
        coalesce(nullif(btrim(coalesce(q->>'method', '')), ''), 'transfer'),
        coalesce(q->>'note', ''), exp_ref, expense_space, 'pending'
      );
      SELECT * INTO STRICT s FROM budget_savings.settlements WHERE id = target;
    ELSE
      target := budget_savings.change_settlement_0360(h, actor, cmd, q);
      SELECT * INTO STRICT s FROM budget_savings.settlements WHERE id = target;
    END IF;
  ELSE
    SELECT * INTO previous FROM budget_savings.settlements
      WHERE id = (q->>'id')::uuid AND actor IN (sender_id, receiver_id) FOR UPDATE;
    IF NOT FOUND OR (op = 'settlement.reverse' AND actor <> previous.receiver_id) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    s := previous;
    target := s.id;
    IF s.expense_id IS NOT NULL THEN
      PERFORM 1 FROM account_platform.resources WHERE id = s.expense_id AND deleted_at IS NULL FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    END IF;
    -- check_space_policy locks accounts ORDER BY id FOR SHARE before couple_spaces FOR UPDATE.
    PERFORM budget_savings.check_space_policy(s.space_id, s.expense_id IS NOT NULL);
    IF s.expense_id IS NOT NULL THEN
      PERFORM 1 FROM account_platform.resource_grants WHERE resource_id = s.expense_id AND revoked_at IS NULL FOR SHARE;
    END IF;
  END IF;

  IF op = 'settlement.create' AND expense_space IS NULL THEN
    IF s.expense_id IS NOT NULL THEN
      PERFORM 1 FROM account_platform.resource_grants WHERE resource_id = s.expense_id AND revoked_at IS NULL FOR SHARE;
    END IF;
    PERFORM budget_savings.check_space_policy(s.space_id, s.expense_id IS NOT NULL);
  END IF;
  IF budget_savings.settlement_visible(h, s) IS NOT TRUE OR NOT isfinite(s.settled_on) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF op IN ('settlement.create', 'settlement.confirm') THEN
    IF s.expense_id IS NOT NULL THEN
      IF NOT EXISTS (SELECT 1 FROM budget_savings.expenses WHERE id = s.expense_id AND currency = s.currency)
        OR budget_savings.expense_remaining(s.expense_id, s.receiver_id, s.space_id) < s.amount THEN
        RAISE EXCEPTION 'invalid outstanding' USING ERRCODE = '22023';
      END IF;
    END IF;
    SELECT (x->>'net')::numeric INTO outstanding
      FROM jsonb_array_elements(budget_savings.compute_balances_for_space(h, s.space_id)) x
      WHERE x->>'currency' = s.currency;
    IF outstanding IS NULL OR (CASE WHEN actor = s.receiver_id THEN outstanding ELSE -outstanding END) < s.amount THEN
      RAISE EXCEPTION 'invalid outstanding' USING ERRCODE = '22023';
    END IF;
  END IF;
  IF op <> 'settlement.create' THEN
    target := budget_savings.change_settlement_0360(h, actor, cmd, q);
    SELECT * INTO STRICT s FROM budget_savings.settlements WHERE id = target;
  END IF;
  IF s.expense_id IS NOT NULL THEN
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason, before_value, after_value)
      VALUES (cmd, s.expense_id, actor, op, coalesce(nullif(btrim(q->>'reason'), ''), op),
        jsonb_build_object('status', previous.status, 'version', previous.version),
        jsonb_build_object('settlementId', s.id, 'status', s.status, 'version', s.version, 'amount', s.amount::text, 'currency', s.currency));
  END IF;
  RETURN target;
END;
$$;
REVOKE ALL ON FUNCTION budget_savings.change_settlement(text, uuid, uuid, jsonb) FROM PUBLIC;

-- Allow querying balances for a specific Space and expose legacy open-window
-- Frozen Space balances inside workspace without polluting active Space totals.
ALTER FUNCTION app_internal.read_budget_savings(text, jsonb)
  RENAME TO read_budget_savings_0363;
CREATE FUNCTION app_internal.read_budget_savings(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  target_space uuid;
  projection jsonb;
  legacy jsonb;
BEGIN
  IF q->>'view' = 'balances' AND nullif(q->>'spaceId', '') IS NOT NULL THEN
    IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
    target_space := (q->>'spaceId')::uuid;
    IF NOT EXISTS (
      SELECT 1 FROM account_platform.couple_memberships m
      WHERE m.space_id = target_space AND m.account_id = actor
    ) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN budget_savings.compute_balances_for_space(h, target_space);
  END IF;

  projection := app_internal.read_budget_savings_0363(h, q);
  IF q->>'view' = 'workspace' AND actor IS NOT NULL THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'spaceId', cs.id,
      'state', cs.state,
      'processingUntil', d.processing_until,
      'balances', budget_savings.compute_balances_for_space(h, cs.id)
    ) ORDER BY cs.created_at DESC), '[]'::jsonb)
    INTO legacy
    FROM account_platform.couple_memberships am
    JOIN account_platform.couple_spaces cs ON cs.id = am.space_id
    JOIN account_platform.space_disconnects d ON d.space_id = cs.id
    WHERE am.account_id = actor
      AND cs.state IN ('disconnecting', 'frozen')
      AND d.processing_until > clock_timestamp()
      AND d.initiated_at + interval '30 days' > clock_timestamp();
    RETURN projection || jsonb_build_object('legacySpaceBalances', legacy);
  END IF;
  RETURN projection;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.read_budget_savings_0363(text, jsonb),
  app_internal.read_budget_savings(text, jsonb) FROM PUBLIC;

-- ============================================================================
-- 4. REV-0110 (Space part): Post-30-day Frozen -> Closed transition
-- ============================================================================

DO $policy$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
  FROM pg_constraint
  WHERE conrelid = 'app_internal.pairing_request_policies'::regclass
    AND conname = 'pairing_request_policies_action_check';
  IF v_def IS NOT NULL AND position('space_finalize' in v_def) = 0 THEN
    ALTER TABLE app_internal.pairing_request_policies
      DROP CONSTRAINT pairing_request_policies_action_check;
    EXECUTE format(
      'ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action = ''space_finalize'')',
      substring(v_def from 'CHECK \((.*)\)')
    );
  END IF;
END;
$policy$;

INSERT INTO app_internal.pairing_request_policies(action, max_requests, window_seconds)
VALUES ('space_finalize', 10, 60)
ON CONFLICT (action) DO NOTHING;

CREATE FUNCTION app_internal.finalize_expired_space(
  p_session_hash text,
  p_command uuid,
  p_space uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  actor uuid;
  current_space account_platform.couple_spaces%ROWTYPE;
  disconnect_row account_platform.space_disconnects%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  revision bigint;
BEGIN
  IF p_command IS NULL OR p_space IS NULL THEN
    RAISE EXCEPTION 'invalid finalize request' USING ERRCODE = '22023';
  END IF;
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR NOT EXISTS (
    SELECT 1 FROM account_platform.couple_memberships
    WHERE space_id = p_space AND account_id = actor
  ) THEN
    RAISE EXCEPTION 'finalize denied' USING ERRCODE = '42501';
  END IF;

  PERFORM 1 FROM account_platform.accounts WHERE id IN (
    SELECT account_id FROM account_platform.couple_memberships WHERE space_id = p_space
  ) ORDER BY id FOR UPDATE;
  PERFORM 1 FROM account_platform.sessions
    WHERE account_id = actor AND token_hash = p_session_hash
      AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'finalize denied' USING ERRCODE = '42501'; END IF;

  SELECT * INTO current_space FROM account_platform.couple_spaces WHERE id = p_space FOR UPDATE;
  fingerprint := encode(sha256(convert_to(jsonb_build_array('space.finalize', p_space)::text, 'UTF8')), 'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor AND command_id = p_command;
  IF FOUND THEN
    IF prior.module <> 'M10' OR prior.action <> 'space.finalize' OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  IF current_space.state <> 'frozen' THEN
    RAISE EXCEPTION 'space not frozen' USING ERRCODE = '23505';
  END IF;
  SELECT * INTO disconnect_row FROM account_platform.space_disconnects WHERE space_id = p_space FOR SHARE;
  IF NOT FOUND OR disconnect_row.processing_until > clock_timestamp() THEN
    RAISE EXCEPTION 'processing window active' USING ERRCODE = '23505';
  END IF;

  UPDATE account_platform.couple_spaces SET state = 'closed'
    WHERE id = p_space RETURNING version INTO revision;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, p_command, 'M10', 'space.finalize', fingerprint, p_space);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'space.finalize', p_space);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_space, revision, 'space.closed');
  RETURN p_space;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.finalize_expired_space(text, uuid, uuid) FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION
      app_internal.set_photobook_archive_0223(text, uuid, uuid, bigint, text, boolean),
      app_internal.trash_photobook_0223(text, uuid, uuid, bigint, boolean),
      app_internal.trash_calendar_event_0299(text, uuid, uuid, bigint, text, boolean),
      app_internal.m09_resolve_target_for_account_0413(uuid, text, text, text, uuid),
      app_internal.m09_set_reaction_0408(text, uuid, text, text, uuid, text),
      app_internal.m09_create_comment_0409(text, uuid, text, text, uuid, text, uuid, uuid[]),
      app_internal.m09_edit_comment_0409(text, uuid, uuid, bigint, text, uuid[]),
      app_internal.m09_delete_comment_0413(text, uuid, uuid, bigint),
      app_internal.m09_set_target_mode_0407(text, uuid, text, text, uuid, text, bigint),
      app_internal.m09_set_source_capability_0407(text, uuid, text, text, uuid, uuid, boolean, boolean, bigint),
      app_internal.read_budget_savings_0363(text, jsonb)
    FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION
      app_internal.set_photobook_archive(text, uuid, uuid, bigint, text, boolean),
      app_internal.trash_photobook(text, uuid, uuid, bigint, boolean),
      app_internal.trash_calendar_event(text, uuid, uuid, bigint, text, boolean),
      app_internal.m09_set_reaction(text, uuid, text, text, uuid, text),
      app_internal.m09_create_comment(text, uuid, text, text, uuid, text, uuid, uuid[]),
      app_internal.m09_edit_comment(text, uuid, uuid, bigint, text, uuid[]),
      app_internal.m09_delete_comment(text, uuid, uuid, bigint),
      app_internal.m09_set_target_mode(text, uuid, text, text, uuid, text, bigint),
      app_internal.m09_set_source_capability(text, uuid, text, text, uuid, uuid, boolean, boolean, bigint),
      app_internal.read_budget_savings(text, jsonb),
      app_internal.finalize_expired_space(text, uuid, uuid)
    TO ourspace_runtime;
  END IF;
END;
$runtime$;
