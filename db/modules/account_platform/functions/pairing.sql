-- Account Platform / Pairing

CREATE FUNCTION app_internal.check_couple_membership()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID;
    invitation account_platform.pairing_invitations%ROWTYPE;
    total INTEGER;
    matched INTEGER;
BEGIN
    IF TG_TABLE_NAME = 'couple_spaces' THEN
        target := NEW.id;
    ELSIF TG_OP = 'DELETE' THEN
        target := OLD.space_id;
    ELSE
        target := NEW.space_id;
    END IF;
    SELECT i.* INTO invitation FROM account_platform.couple_spaces s
    JOIN account_platform.pairing_invitations i ON i.id = s.invitation_id
        WHERE s.id = target;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    SELECT count(*), count(*) FILTER (WHERE account_id IN (invitation.creator_id, invitation.accepted_by))
    INTO total, matched FROM account_platform.couple_memberships WHERE space_id = target;
    IF invitation.state <> 'consumed' OR total <> 2 OR matched <> 2 THEN
        RAISE EXCEPTION 'space requires exactly two consenting identities'
            USING ERRCODE = '23514';
    END IF;
    RETURN NULL;
END
$$;

CREATE FUNCTION app_internal.check_disconnect_state()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM account_platform.couple_spaces WHERE id = NEW.space_id
        AND state = 'active') THEN
        RAISE EXCEPTION 'disconnect requires inactive space' USING ERRCODE = '23514';
    END IF;
    RETURN NULL;
END;
$$;

CREATE FUNCTION app_internal.confirm_pairing(
    p_session_hash TEXT,
    p_command UUID,
    p_id UUID,
    p_recipient UUID,
    p_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    invitation account_platform.pairing_invitations%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    space UUID;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_id IS NULL OR p_recipient IS NULL OR p_version IS NULL
        OR p_version < 1 OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'explicit pairing confirmation required' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'pairing denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO invitation FROM account_platform.pairing_invitations i
        WHERE i.id = p_id;
    IF NOT FOUND OR invitation.creator_id <> actor OR invitation.accepted_by IS DISTINCT
        FROM p_recipient THEN
        RAISE EXCEPTION 'pairing denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts a WHERE a.id IN (actor, p_recipient)
        ORDER BY a.id FOR UPDATE;
    IF (SELECT count(*) FROM account_platform.accounts a WHERE a.id IN (actor, p_recipient)
        AND a.state = 'active') <> 2 THEN
        RAISE EXCEPTION 'pairing denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions s WHERE s.token_hash = p_session_hash
        AND s.account_id = actor
        AND s.revoked_at IS NULL AND s.expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'pairing denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO invitation FROM account_platform.pairing_invitations i
        WHERE i.id = p_id FOR UPDATE;
    fingerprint := encode(sha256(convert_to(p_id::TEXT || ':' || p_recipient::TEXT || ':' ||
        p_version::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts r WHERE r.actor_id = actor
        AND r.command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'pairing.confirm'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'pairing command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF invitation.state <> 'awaiting_confirmation' OR invitation.version <> p_version
        OR invitation.expires_at <= clock_timestamp() OR invitation.accepted_by IS DISTINCT
        FROM p_recipient
        OR EXISTS (SELECT 1 FROM account_platform.couple_memberships m
        WHERE m.account_id IN (actor, p_recipient) AND m.space_state = 'active') THEN
        RAISE EXCEPTION 'pairing denied' USING ERRCODE = '42501';
    END IF;
    UPDATE account_platform.pairing_invitations i SET state = 'consumed', confirmed_at =
        clock_timestamp(), ended_at = clock_timestamp()
    WHERE i.id = p_id RETURNING i.version INTO revision;
    space := gen_random_uuid();
    INSERT INTO account_platform.couple_spaces(id, invitation_id) VALUES (space, p_id);
    INSERT INTO account_platform.couple_memberships(space_id, account_id, slot)
        VALUES (space, actor, 1), (space, p_recipient, 2);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'pairing.confirm', fingerprint, space);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'pairing.confirm', space);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_id, revision, 'pairing.confirmed');
    RETURN space;
END
$$;

CREATE FUNCTION app_internal.consume_pairing_request(p_session_hash TEXT, p_action TEXT)
RETURNS TABLE(allowed BOOLEAN, retry_after INTEGER)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID;
    v_policy app_internal.pairing_request_policies%ROWTYPE;
    v_budget app_internal.pairing_request_budgets%ROWTYPE;
    v_now TIMESTAMPTZ;
BEGIN
    v_actor := app_internal.session_actor(p_session_hash);
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_policy FROM app_internal.pairing_request_policies
        WHERE action = p_action;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'policy unavailable' USING ERRCODE = '55000';
    END IF;
    INSERT INTO app_internal.pairing_request_budgets(account_id, action, window_started_at, requests)
    VALUES (v_actor, p_action, clock_timestamp(), 1) ON CONFLICT DO NOTHING;
    IF FOUND THEN
        RETURN QUERY SELECT TRUE, 0;
        RETURN;
    END IF;
    SELECT * INTO v_budget FROM app_internal.pairing_request_budgets
    WHERE account_id = v_actor AND action = p_action FOR UPDATE;
    v_now := clock_timestamp();
    IF v_budget.window_started_at + make_interval(secs => v_policy.window_seconds) <= v_now THEN
        UPDATE app_internal.pairing_request_budgets SET window_started_at = v_now, requests = 1
        WHERE account_id = v_actor AND action = p_action;
        RETURN QUERY SELECT TRUE, 0;
    ELSIF v_budget.requests < v_policy.max_requests THEN
        UPDATE app_internal.pairing_request_budgets SET requests = requests+1
        WHERE account_id = v_actor AND action = p_action;
        RETURN QUERY SELECT TRUE, 0;
    ELSE
        RETURN QUERY SELECT FALSE, GREATEST(1, ceil(extract(epoch FROM
            v_budget.window_started_at + make_interval(secs => v_policy.window_seconds) - v_now))::INTEGER);
    END IF;
END;
$$;

CREATE FUNCTION app_internal.create_pairing_invitation(
    p_session_hash TEXT,
    p_id UUID,
    p_invite_hash TEXT
)
RETURNS TABLE(id UUID, state TEXT, expires_at TIMESTAMP WITH TIME ZONE, version BIGINT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
BEGIN
    IF p_id IS NULL OR p_invite_hash IS NULL OR p_invite_hash !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'invalid invitation input' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    -- All pairing commands must lock accounts before invitations/memberships.
    PERFORM 1 FROM account_platform.accounts a WHERE a.id = actor AND a.state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions s WHERE s.token_hash = p_session_hash
        AND s.account_id = actor
        AND s.revoked_at IS NULL AND s.expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts r WHERE r.actor_id = actor
        AND r.command_id = p_id;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'pairing.invite'
            OR prior.request_hash <> p_invite_hash THEN
            RAISE EXCEPTION 'invitation command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN QUERY SELECT i.id, i.state, i.expires_at, i.version
            FROM account_platform.pairing_invitations i
        WHERE i.id = prior.result_ref AND i.creator_id = actor;
        RETURN;
    END IF;
    IF EXISTS (SELECT 1 FROM account_platform.couple_memberships m
        WHERE m.account_id = actor AND m.space_state = 'active') THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    INSERT INTO account_platform.pairing_invitations(id, creator_id, token_hash)
        VALUES (p_id, actor, p_invite_hash);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_id, 'M10', 'pairing.invite', p_invite_hash, p_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_id, 'M10', 'pairing.invite', p_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_id, 'M10', p_id, 1, 'pairing.invited');
    RETURN QUERY SELECT i.id, i.state, i.expires_at, i.version FROM account_platform.pairing_invitations
        i WHERE i.id = p_id;
END
$_$;

CREATE FUNCTION app_internal.decide_pairing_invitation(
    p_session_hash TEXT,
    p_command UUID,
    p_id UUID,
    p_action TEXT,
    p_invite_hash TEXT
)
RETURNS TABLE(id UUID, state TEXT, version BIGINT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    invitation account_platform.pairing_invitations%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    changed_version BIGINT;
BEGIN
    IF p_command IS NULL OR p_id IS NULL OR p_action IS NULL OR p_action NOT IN ('accept', 'reject',
        'revoke')
        OR (p_action <> 'revoke' AND (p_invite_hash IS NULL OR p_invite_hash !~ '^[0-9a-f]{64}$'))
        THEN
        RAISE EXCEPTION 'invalid invitation input' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO invitation FROM account_platform.pairing_invitations i
        WHERE i.id = p_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    -- Stable global account lock order prevents crossed invitations deadlocking.
    PERFORM 1 FROM account_platform.accounts a WHERE a.id IN (actor, invitation.creator_id)
        ORDER BY a.id FOR UPDATE;
    IF NOT EXISTS (SELECT 1 FROM account_platform.accounts a WHERE a.id = actor
        AND a.state = 'active') THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions s WHERE s.token_hash = p_session_hash
        AND s.account_id = actor
        AND s.revoked_at IS NULL AND s.expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO invitation FROM account_platform.pairing_invitations i
        WHERE i.id = p_id FOR UPDATE;
    IF (p_action = 'revoke' AND actor <> invitation.creator_id)
        OR (p_action <> 'revoke' AND (actor = invitation.creator_id
        OR p_invite_hash <> invitation.token_hash)) THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(p_id::TEXT || ':' || p_action || ':' || COALESCE(
        p_invite_hash, ''), 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts r WHERE r.actor_id = actor
        AND r.command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'pairing.' || p_action
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'invitation command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN QUERY SELECT i.id, i.state, i.version FROM account_platform.pairing_invitations i
            WHERE i.id = p_id;
        RETURN;
    END IF;
    IF invitation.state NOT IN ('pending', 'awaiting_confirmation')
        OR invitation.expires_at <= clock_timestamp()
        OR (p_action <> 'revoke' AND invitation.accepted_by IS NOT NULL
        AND invitation.accepted_by <> actor) THEN
        RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
    END IF;
    IF p_action = 'accept' THEN
        IF invitation.state <> 'pending'
            OR NOT EXISTS (SELECT 1 FROM account_platform.accounts a
            WHERE a.id = invitation.creator_id AND a.state = 'active')
            OR EXISTS (SELECT 1 FROM account_platform.couple_memberships m
            WHERE m.account_id IN (actor, invitation.creator_id) AND m.space_state = 'active') THEN
            RAISE EXCEPTION 'invitation denied' USING ERRCODE = '42501';
        END IF;
        UPDATE account_platform.pairing_invitations i SET state = 'awaiting_confirmation',
            accepted_by = actor, accepted_at = clock_timestamp()
        WHERE i.id = p_id RETURNING i.version INTO changed_version;
    ELSE
        UPDATE account_platform.pairing_invitations i SET state = CASE p_action
            WHEN 'revoke' THEN 'revoked' ELSE 'rejected' END, ended_at = clock_timestamp()
        WHERE i.id = p_id RETURNING i.version INTO changed_version;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'pairing.' || p_action, fingerprint, p_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'pairing.' || p_action, p_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_id, changed_version, 'pairing.' ||
        p_action);
    RETURN QUERY SELECT i.id, i.state, i.version FROM account_platform.pairing_invitations i
        WHERE i.id = p_id;
END
$_$;

CREATE FUNCTION app_internal.disconnect_actor(p_session_hash TEXT, p_provider_token TEXT)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    claims JSONB;
    now_epoch NUMERIC;
    requires_mfa BOOLEAN;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    claims := app_internal.provider_claims(p_provider_token);
    IF actor IS NULL OR actor IS DISTINCT FROM (claims->>'sub')::UUID THEN
        RAISE EXCEPTION 'disconnect denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'disconnect denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'disconnect denied' USING ERRCODE = '42501';
    END IF;
    now_epoch := extract(epoch FROM clock_timestamp());
    IF jsonb_typeof(claims->'amr') IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'reauthentication required' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(claims->'amr') method
        WHERE method->>'method' = 'password' AND jsonb_typeof(method->'timestamp') = 'number'
        AND (method->>'timestamp')::NUMERIC BETWEEN now_epoch-300 AND now_epoch) THEN
        RAISE EXCEPTION 'reauthentication required' USING ERRCODE = '42501';
    END IF;
    SELECT EXISTS (SELECT 1 FROM account_platform.mfa_enrollments WHERE account_id = actor
        AND verified_at IS NOT NULL AND state NOT IN ('cancelled', 'disabled')) INTO requires_mfa;
    IF requires_mfa AND (claims->>'aal' IS DISTINCT FROM 'aal2' OR NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(claims->'amr') method
        WHERE method->>'method' IN ('totp', 'mfa/recovery_code') AND jsonb_typeof(method->
        'timestamp') = 'number'
        AND (method->>'timestamp')::NUMERIC BETWEEN now_epoch-300 AND now_epoch)) THEN
        RAISE EXCEPTION 'fresh MFA required' USING ERRCODE = '42501';
    END IF;
    RETURN actor;
END;
$$;

CREATE FUNCTION app_internal.disconnect_space(
    p_session_hash TEXT,
    p_provider_token TEXT,
    p_command UUID,
    p_space UUID,
    p_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_space account_platform.couple_spaces%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_space IS NULL OR p_version IS NULL OR p_version < 1
        OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'explicit disconnect confirmation required'
            USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR NOT EXISTS (SELECT 1 FROM account_platform.couple_memberships
        WHERE space_id = p_space AND account_id = actor) THEN
        RAISE EXCEPTION 'disconnect denied' USING ERRCODE = '42501';
    END IF;
    -- Same account ordering as pairing, before session/Space/invitation locks.
    PERFORM 1 FROM account_platform.accounts WHERE id IN
    (SELECT account_id FROM account_platform.couple_memberships WHERE space_id = p_space)
        ORDER BY id FOR UPDATE;
    IF app_internal.disconnect_actor(p_session_hash, p_provider_token) IS DISTINCT
        FROM actor THEN
        RAISE EXCEPTION 'disconnect denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO current_space FROM account_platform.couple_spaces
        WHERE id = p_space FOR UPDATE;
    fingerprint := encode(sha256(convert_to(p_space::TEXT || ':' || p_version::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'space.disconnect'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF current_space.state <> 'active' OR current_space.version <> p_version THEN
        RAISE EXCEPTION 'disconnect conflict' USING ERRCODE = '23505';
    END IF;
    INSERT INTO account_platform.space_disconnects(space_id, initiated_by)
        VALUES (p_space, actor);
    UPDATE account_platform.couple_spaces SET state = 'disconnecting'
        WHERE id = p_space;
    UPDATE account_platform.couple_spaces SET state = 'frozen' WHERE id = p_space
        RETURNING version INTO revision;
    UPDATE account_platform.pairing_invitations SET state = 'revoked', ended_at = clock_timestamp()
    WHERE state IN ('pending', 'awaiting_confirmation') AND
    (creator_id IN (SELECT account_id FROM account_platform.couple_memberships
        WHERE space_id = p_space)
        OR accepted_by IN (SELECT account_id FROM account_platform.couple_memberships
        WHERE space_id = p_space));
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'space.disconnect', fingerprint, p_space);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'space.disconnect', p_space);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_space, revision, 'space.disconnected');
    RETURN p_space;
END;
$$;

CREATE FUNCTION app_internal.finalize_expired_space(
    p_session_hash TEXT,
    p_command UUID,
    p_space UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_space account_platform.couple_spaces%ROWTYPE;
    disconnect_row account_platform.space_disconnects%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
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
        SELECT account_id FROM account_platform.couple_memberships
        WHERE space_id = p_space
    ) ORDER BY id FOR UPDATE;
    PERFORM 1 FROM account_platform.sessions
    WHERE account_id = actor AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'finalize denied' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO current_space FROM account_platform.couple_spaces
        WHERE id = p_space FOR UPDATE;
    fingerprint := encode(sha256(convert_to(jsonb_build_array('space.finalize', p_space)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'space.finalize'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    IF current_space.state <> 'frozen' THEN
        RAISE EXCEPTION 'space not frozen' USING ERRCODE = '23505';
    END IF;
    SELECT * INTO disconnect_row FROM account_platform.space_disconnects
        WHERE space_id = p_space FOR SHARE;
    IF NOT FOUND OR disconnect_row.processing_until > clock_timestamp() THEN
        RAISE EXCEPTION 'processing window active' USING ERRCODE = '23505';
    END IF;

    UPDATE account_platform.couple_spaces SET state = 'closed'
    WHERE id = p_space RETURNING version INTO revision;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'space.finalize', fingerprint, p_space);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'space.finalize', p_space);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_space, revision, 'space.closed');
    RETURN p_space;
END;
$$;

CREATE FUNCTION app_internal.guard_couple_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_TABLE_NAME = 'couple_memberships' THEN
        IF (NEW.space_id, NEW.account_id, NEW.slot, NEW.joined_at)
        IS DISTINCT FROM (OLD.space_id, OLD.account_id, OLD.slot, OLD.joined_at) THEN
            RAISE EXCEPTION 'immutable couple membership' USING ERRCODE = '23514';
        END IF;
    ELSE
        IF (NEW.id, NEW.invitation_id, NEW.created_at) IS DISTINCT
            FROM (OLD.id, OLD.invitation_id, OLD.created_at)
            OR NOT ((OLD.state = 'active' AND NEW.state = 'disconnecting')
            OR (OLD.state = 'disconnecting' AND NEW.state = 'frozen')
            OR (OLD.state = 'frozen' AND NEW.state IN ('archived', 'closed'))
            OR (OLD.state = 'archived' AND NEW.state = 'closed')) THEN
            RAISE EXCEPTION 'invalid couple space transition' USING ERRCODE = '23514';
        END IF;
        NEW.version := OLD.version+1;
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.guard_disconnect_record()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    RAISE EXCEPTION 'immutable disconnect origin' USING ERRCODE = '23514';
END;
$$;

CREATE FUNCTION app_internal.guard_pairing_invitation()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.state <> 'pending' OR NEW.version <> 1 THEN
            RAISE EXCEPTION 'invalid invitation initial state' USING ERRCODE = '23514';
        END IF;
        RETURN NEW;
    END IF;
    IF (NEW.id, NEW.creator_id, NEW.token_hash, NEW.created_at, NEW.expires_at)
    IS DISTINCT FROM (OLD.id, OLD.creator_id, OLD.token_hash, OLD.created_at, OLD.expires_at)
        OR OLD.state IN ('consumed', 'rejected', 'revoked', 'expired')
        OR (OLD.accepted_by IS NOT NULL AND
        (NEW.accepted_by, NEW.accepted_at) IS DISTINCT FROM (OLD.accepted_by, OLD.accepted_at)) THEN
        RAISE EXCEPTION 'immutable invitation' USING ERRCODE = '23514';
    END IF;
    IF NOT ((OLD.state = 'pending' AND NEW.state IN ('awaiting_confirmation', 'rejected', 'revoked',
        'expired'))
        OR (OLD.state = 'awaiting_confirmation' AND NEW.state IN ('consumed', 'rejected', 'revoked',
        'expired'))) THEN
        RAISE EXCEPTION 'invalid invitation transition' USING ERRCODE = '23514';
    END IF;
    IF (NEW.state IN ('awaiting_confirmation', 'consumed') AND clock_timestamp() >= OLD.expires_at)
        OR (NEW.state = 'expired' AND clock_timestamp() < OLD.expires_at) THEN
        RAISE EXCEPTION 'invalid invitation expiry' USING ERRCODE = '23514';
    END IF;
    NEW.version := OLD.version + 1;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.inspect_pairing_invitation(
    p_session_hash TEXT,
    p_id UUID,
    p_invite_hash TEXT DEFAULT NULL::TEXT
)
RETURNS TABLE(
    id UUID,
    state TEXT,
    expires_at TIMESTAMP WITH TIME ZONE,
    version BIGINT,
    creator_id UUID,
    creator_name TEXT,
    recipient_id UUID,
    recipient_name TEXT,
    space_id UUID
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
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
$$;

CREATE FUNCTION app_internal.list_my_spaces(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    state TEXT,
    version BIGINT,
    created_at TIMESTAMP WITH TIME ZONE,
    partner_id UUID,
    partner_name TEXT,
    disconnected_at TIMESTAMP WITH TIME ZONE,
    processing_until TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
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
$$;

CREATE FUNCTION app_internal.lock_active_space_write(p_session_hash TEXT, p_space UUID)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_state TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR NOT EXISTS (SELECT 1 FROM account_platform.couple_memberships
        WHERE space_id = p_space AND account_id = actor) THEN
        RAISE EXCEPTION 'shared write denied' USING ERRCODE = '42501';
    END IF;
    -- Order matches disconnect/pairing; locks live until surrounding transaction ends.
    PERFORM 1 FROM account_platform.accounts WHERE id IN
    (SELECT account_id FROM account_platform.couple_memberships WHERE space_id = p_space)
        ORDER BY id FOR SHARE;
    IF app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'shared write denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'shared write denied' USING ERRCODE = '42501';
    END IF;
    SELECT state INTO current_state FROM account_platform.couple_spaces
        WHERE id = p_space FOR SHARE;
    IF current_state IS DISTINCT FROM 'active' THEN
        RAISE EXCEPTION 'shared write denied' USING ERRCODE = '42501';
    END IF;
    RETURN actor;
END;
$$;

CREATE FUNCTION app_internal.require_active_space_for_shared_resource(
    p_resource_id UUID,
    p_for_update BOOLEAN DEFAULT FALSE
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_space UUID;
    v_state TEXT;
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

CREATE FUNCTION app_internal.list_pairing_invitations(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    state TEXT,
    expires_at TIMESTAMP WITH TIME ZONE,
    version BIGINT,
    creator_id UUID,
    creator_name TEXT,
    recipient_id UUID,
    recipient_name TEXT,
    space_id UUID
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT inspected.* FROM (
        SELECT i.id FROM account_platform.pairing_invitations i
        WHERE app_internal.session_actor(p_session_hash) IN (i.creator_id, i.accepted_by)
        ORDER BY i.created_at DESC, i.id LIMIT 100
    ) own CROSS JOIN LATERAL app_internal.inspect_pairing_invitation(p_session_hash, own.id, NULL)
        inspected;
$$;
