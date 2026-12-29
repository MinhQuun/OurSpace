-- Stage 13.08 (M10 ST-23, D36, AC-M10-85..89, QA-30):
-- Account Deactivate & Delete Request lifecycle with fresh step-up authentication,
-- atomic Space freeze, Partner data preservation, and explicit OP-01/OP-02 purge lock.
-- Never reports 'deleted' while a request is pending_policy_lock / deletion_requested.

-- 1. Account lifecycle requests table (strict RLS, owner-only internal access).
CREATE TABLE account_platform.account_lifecycle_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  request_type text NOT NULL CHECK (request_type IN ('deactivate', 'delete_request')),
  status text NOT NULL CHECK (status IN ('active_deactivated', 'pending_policy_lock', 'processing')),
  policy_lock_reason text CHECK (policy_lock_reason IS NULL OR length(btrim(policy_lock_reason)) BETWEEN 1 AND 120),
  disconnected_space_id uuid REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  command_id uuid NOT NULL,
  requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (account_id, command_id)
);

CREATE INDEX account_lifecycle_requests_by_account
  ON account_platform.account_lifecycle_requests(account_id, requested_at DESC, id DESC);

ALTER TABLE account_platform.account_lifecycle_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_platform.account_lifecycle_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE account_platform.account_lifecycle_requests FROM PUBLIC;

-- 2. Read current account lifecycle status & impact summary for ST-23.
CREATE FUNCTION app_internal.read_account_lifecycle_status(p_session_hash text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_account_state text;
  v_space jsonb := NULL;
  v_req jsonb := NULL;
  v_owned_resources bigint := 0;
  v_shared_books bigint := 0;
  v_published_books bigint := 0;
  v_confirmed_obligations bigint := 0;
  v_sealed_capsules bigint := 0;
  v_active_sessions bigint := 0;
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
    'version', s.version::text,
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

  SELECT count(*)::bigint INTO v_owned_resources
  FROM account_platform.resources
  WHERE owner_id = v_actor AND deleted_at IS NULL;

  SELECT count(DISTINCT pb.id)::bigint INTO v_shared_books
  FROM photobooks.photobooks pb
  JOIN account_platform.resources r ON r.id = pb.id AND r.deleted_at IS NULL
  WHERE pb.owner_id = v_actor
    AND EXISTS (
      SELECT 1 FROM account_platform.resource_grants g
      WHERE g.resource_id = pb.id AND g.grantee_id <> v_actor AND g.revoked_at IS NULL
    );

  SELECT count(*)::bigint INTO v_published_books
  FROM photobooks.photobooks pb
  JOIN account_platform.resources r ON r.id = pb.id AND r.deleted_at IS NULL
  WHERE pb.owner_id = v_actor AND pb.published_publication_id IS NOT NULL;

  SELECT
    (
      SELECT count(*)::bigint
      FROM budget_savings.settlements st
      WHERE (st.sender_id = v_actor OR st.receiver_id = v_actor)
        AND st.status = 'confirmed'
    ) + (
      SELECT count(*)::bigint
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

  SELECT count(*)::bigint INTO v_sealed_capsules
  FROM special_moments.time_capsules c
  JOIN account_platform.resources r ON r.id = c.id AND r.deleted_at IS NULL
  WHERE c.owner_id = v_actor AND c.state = 'sealed';

  SELECT count(*)::bigint INTO v_active_sessions
  FROM account_platform.sessions
  WHERE account_id = v_actor AND revoked_at IS NULL AND expires_at > clock_timestamp();

  RETURN jsonb_build_object(
    'accountId', v_actor,
    'accountState', v_account_state,
    'reportedDeleted', false,
    'activeSpace', v_space,
    'latestRequest', v_req,
    'policyLock', jsonb_build_object(
      'finalPurgeBlocked', true,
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
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_account_lifecycle_status(text) FROM PUBLIC;

-- 3. Deactivate own account (reversible; requires fresh step-up password + MFA if enabled).
--    Revokes all sessions; preserves Space, Partner contributions, and confirmed M07 obligations.
CREATE FUNCTION app_internal.deactivate_my_account(
  p_session_hash text,
  p_provider_token text,
  p_command uuid,
  p_confirmed boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_req_id uuid;
  v_revoked_sessions integer := 0;
BEGIN
  IF p_command IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'explicit deactivation confirmation required' USING ERRCODE = '22023';
  END IF;

  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  -- Lock account and verify fresh signed step-up proof (password <= 300s + MFA aal2 if enrolled).
  PERFORM 1 FROM account_platform.accounts WHERE id = v_actor FOR UPDATE;
  IF app_internal.disconnect_actor(p_session_hash, p_provider_token) IS DISTINCT FROM v_actor THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array('account.deactivate', v_actor)::text, 'UTF8')), 'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M10' OR v_prior.action <> 'account.deactivate' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN jsonb_build_object(
      'requestId', v_prior.result_ref,
      'accountState', 'deactivated',
      'status', 'active_deactivated',
      'reportedDeleted', false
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
  VALUES(
    v_req_id, v_actor, 'deactivate', 'active_deactivated', NULL, p_command
  );

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES(v_actor, p_command, 'M10', 'account.deactivate', v_fingerprint, v_req_id);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', 'account.deactivate', v_actor);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', v_actor, 1, 'account.deactivated');

  RETURN jsonb_build_object(
    'requestId', v_req_id,
    'accountState', 'deactivated',
    'status', 'active_deactivated',
    'sessionsRevoked', v_revoked_sessions,
    'reportedDeleted', false
  );
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.deactivate_my_account(text, text, uuid, boolean) FROM PUBLIC;

-- 4. Request account deletion (QA-30, D36):
--    - Requires fresh step-up password + MFA (if enabled).
--    - Atomically freezes active Couple Space (same account lock order as 0037).
--    - Revokes caller sessions, pending pairing invitations, and non-preserved active grants.
--    - Preserves Partner contributions, Published Photobooks, M08 delivered letters, and confirmed M07 ledger.
--    - Sets state to 'deletion_requested' / 'pending_policy_lock' (OP-01/OP-02 POLICY_BLOCKED); NEVER reports 'deleted'.
CREATE FUNCTION app_internal.request_account_deletion(
  p_session_hash text,
  p_provider_token text,
  p_command uuid,
  p_confirmed boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_active_space uuid := NULL;
  v_rechecked_space uuid := NULL;
  v_disconnected_space uuid := NULL;
  v_revision bigint;
  v_req_id uuid;
  v_revoked_sessions integer := 0;
  v_revoked_grants integer := 0;
BEGIN
  IF p_command IS NULL OR p_confirmed IS DISTINCT FROM true THEN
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
    WHERE id IN (SELECT account_id FROM account_platform.couple_memberships WHERE space_id = v_active_space)
    ORDER BY id FOR UPDATE;
  ELSE
    PERFORM 1 FROM account_platform.accounts WHERE id = v_actor FOR UPDATE;
  END IF;

  IF app_internal.disconnect_actor(p_session_hash, p_provider_token) IS DISTINCT FROM v_actor THEN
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

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array('account.delete_request', v_actor)::text, 'UTF8')), 'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M10' OR v_prior.action <> 'account.delete_request' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN jsonb_build_object(
      'requestId', v_prior.result_ref,
      'accountState', 'deletion_requested',
      'status', 'pending_policy_lock',
      'policyLockReason', 'OP-01/OP-02 POLICY_BLOCKED',
      'reportedDeleted', false
    );
  END IF;

  -- Record command receipt BEFORE inserting outbox rows (outbox_actor_id_command_id_fkey).
  v_req_id := gen_random_uuid();
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES(v_actor, p_command, 'M10', 'account.delete_request', v_fingerprint, v_req_id);

  -- Atomically freeze active Couple Space if still active after lock acquisition.
  IF v_active_space IS NOT NULL THEN
    PERFORM 1 FROM account_platform.couple_spaces
    WHERE id = v_active_space AND state = 'active' FOR UPDATE;
    IF FOUND THEN
      INSERT INTO account_platform.space_disconnects(space_id, initiated_by)
      VALUES(v_active_space, v_actor);
      UPDATE account_platform.couple_spaces SET state = 'disconnecting' WHERE id = v_active_space;
      UPDATE account_platform.couple_spaces SET state = 'frozen' WHERE id = v_active_space RETURNING version INTO v_revision;
      UPDATE account_platform.pairing_invitations
      SET state = 'revoked', ended_at = clock_timestamp()
      WHERE state IN ('pending', 'awaiting_confirmation')
        AND (
          creator_id IN (SELECT account_id FROM account_platform.couple_memberships WHERE space_id = v_active_space)
          OR accepted_by IN (SELECT account_id FROM account_platform.couple_memberships WHERE space_id = v_active_space)
        );
      INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
      VALUES(gen_random_uuid(), v_actor, p_command, 'M10', v_active_space, v_revision, 'space.disconnected');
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
  VALUES(
    v_req_id, v_actor, 'delete_request', 'pending_policy_lock', 'OP-01/OP-02 POLICY_BLOCKED', v_disconnected_space, p_command
  );

  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', 'account.delete_request', v_actor);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', v_actor, 1, 'account.deletion_requested');

  RETURN jsonb_build_object(
    'requestId', v_req_id,
    'accountState', 'deletion_requested',
    'status', 'pending_policy_lock',
    'policyLockReason', 'OP-01/OP-02 POLICY_BLOCKED',
    'disconnectedSpaceId', v_disconnected_space,
    'revokedGrantsCount', v_revoked_grants,
    'sessionsRevoked', v_revoked_sessions,
    'reportedDeleted', false
  );
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.request_account_deletion(text, text, uuid, boolean) FROM PUBLIC;

-- 5. Rate-limit policies & least-privilege runtime grants.
DO $policy$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
  FROM pg_constraint
  WHERE conrelid = 'app_internal.pairing_request_policies'::regclass
    AND conname = 'pairing_request_policies_action_check';
  IF v_def IS NOT NULL AND position('account_lifecycle_read' in v_def) = 0 THEN
    ALTER TABLE app_internal.pairing_request_policies
      DROP CONSTRAINT pairing_request_policies_action_check;
    EXECUTE format(
      'ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action IN (''account_lifecycle_read'',''account_deactivate'',''account_delete_request''))',
      substring(v_def from 'CHECK \((.*)\)')
    );
  END IF;
END;
$policy$;

INSERT INTO app_internal.pairing_request_policies(action, max_requests, window_seconds)
VALUES
  ('account_lifecycle_read', 60, 60),
  ('account_deactivate', 5, 60),
  ('account_delete_request', 5, 60)
ON CONFLICT(action) DO NOTHING;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION
      app_internal.read_account_lifecycle_status(text),
      app_internal.deactivate_my_account(text, text, uuid, boolean),
      app_internal.request_account_deletion(text, text, uuid, boolean)
    TO ourspace_runtime;
  END IF;
END;
$runtime$;
