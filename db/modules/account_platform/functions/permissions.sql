-- Account Platform / Permissions

CREATE FUNCTION app_internal.can_read_resource(p_session_hash TEXT, p_resource UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM account_platform.resources r
        CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
        WHERE r.id = p_resource AND caller.actor IS NOT NULL
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND (r.module <> 'M07' OR NOT EXISTS (
        SELECT FROM account_platform.resource_grants mg
        WHERE mg.resource_id = r.id AND mg.revoked_at IS NULL
        AND NOT budget_savings.reconciliation_open(mg.space_id,
        CASE WHEN r.kind = 'expense' THEN (
        SELECT e.confirmed_at FROM budget_savings.expenses e WHERE e.id = r.id
        AND e.status = 'confirmed'
    ) ELSE '-infinity'::TIMESTAMPTZ END)
    ))
        AND (r.owner_id = caller.actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE g.resource_id = r.id AND g.grantee_id = caller.actor
        AND g.revoked_at IS NULL
        -- Contributor scope requires a domain resolver; never assume whole-object read.
        AND g.role IN ('viewer', 'commenter', 'editor')
        AND (s.state = 'active' OR (s.state IN ('disconnecting', 'frozen')
        AND d.processing_until > statement_timestamp()))
    ))
    );
$$;

CREATE FUNCTION app_internal.guard_resource_grant()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF current_setting('ourspace.photobook_retention_purge', TRUE) = 'on'
            AND CURRENT_USER = pg_get_userbyid((SELECT c.relowner FROM pg_class c
            WHERE c.oid = TG_RELID)) THEN
            RETURN OLD;
        END IF;
        RAISE EXCEPTION 'retain grant history' USING ERRCODE = '23514';
    END IF;
    IF (NEW.id, NEW.resource_id, NEW.granted_by, NEW.grantee_id, NEW.space_id, NEW.role, NEW.granted_at)
    IS DISTINCT FROM (OLD.id, OLD.resource_id, OLD.granted_by, OLD.grantee_id, OLD.space_id, OLD.role,
        OLD.granted_at)
        OR OLD.revoked_at IS NOT NULL
        OR (OLD.revoked_at IS DISTINCT FROM NEW.revoked_at AND NEW.revoked_at IS NULL) THEN
        RAISE EXCEPTION 'immutable grant binding' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.guard_resource_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF (NEW.id, NEW.module, NEW.kind, NEW.owner_id, NEW.created_at) IS DISTINCT
        FROM
    (OLD.id, OLD.module, OLD.kind, OLD.owner_id, OLD.created_at) THEN
        RAISE EXCEPTION 'immutable resource identity' USING ERRCODE = '23514';
    END IF;
    NEW.version := OLD.version+1;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.issue_resource_grant(
    p_session_hash TEXT,
    p_command UUID,
    p_resource UUID,
    p_space UUID,
    p_recipient UUID,
    p_role TEXT,
    p_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource account_platform.resources%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    grant_id UUID;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_resource IS NULL OR p_space IS NULL OR p_recipient IS NULL
        OR p_role IS NULL OR p_role NOT IN ('viewer', 'commenter', 'editor')
        OR p_version IS NULL
        OR p_version < 1 OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'explicit grant required' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_active_space_write(p_session_hash, p_space);
    IF actor = p_recipient OR NOT EXISTS (SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.accounts a ON a.id = m.account_id WHERE m.space_id = p_space
        AND m.account_id = p_recipient AND a.state = 'active') THEN
        RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_resource
        AND owner_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(p_resource::TEXT || ':' || p_space::TEXT || ':' ||
        p_recipient::TEXT || ':' || p_role || ':' || p_version::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'permission.grant'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF resource.version <> p_version THEN
        RAISE EXCEPTION 'permission conflict' USING ERRCODE = '23505';
    END IF;
    IF resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard'
        OR NOT EXISTS (
        SELECT 1 FROM app_internal.resource_role_policies policy WHERE policy.module = resource.module
        AND policy.kind = resource.kind AND policy.role = p_role) THEN
        RAISE EXCEPTION 'permission denied' USING ERRCODE = '42501';
    END IF;
    grant_id := gen_random_uuid();
    INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id, space_id,
        role)
    VALUES (grant_id, p_resource, actor, p_recipient, p_space, p_role);
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_resource
        RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'permission.grant', fingerprint, grant_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'permission.grant', p_resource);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_resource, revision, 'permission.granted');
    RETURN grant_id;
END;
$$;

CREATE FUNCTION app_internal.list_owned_resource_grants(p_session_hash TEXT, p_resource UUID)
RETURNS TABLE(
    grant_id UUID,
    resource_version BIGINT,
    grantee_id UUID,
    space_id UUID,
    role TEXT,
    granted_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT g.id, r.version, g.grantee_id, g.space_id, g.role, g.granted_at
    FROM account_platform.resources r JOIN account_platform.resource_grants g ON g.resource_id = r.id
    WHERE r.id = p_resource AND r.owner_id = app_internal.session_actor(p_session_hash)
        AND g.revoked_at IS NULL
    ORDER BY g.granted_at, g.id;
$$;

CREATE FUNCTION app_internal.list_owned_resource_grants_detailed(
    p_session_hash TEXT,
    p_resource UUID
)
RETURNS TABLE(
    grant_id UUID,
    resource_version BIGINT,
    grantee_id UUID,
    recipient_id UUID,
    recipient_name TEXT,
    space_id UUID,
    space_state TEXT,
    role TEXT,
    granted_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT
    g.id AS grant_id,
        r.version AS resource_version,
        g.grantee_id,
        g.grantee_id AS recipient_id,
        CASE
    WHEN a.state = 'active' AND s.state NOT IN ('closed', 'archived')
    THEN p.display_name
    ELSE NULL
    END AS recipient_name,
        g.space_id,
        s.state AS space_state,
        g.role,
        g.granted_at
    FROM account_platform.resources r
    JOIN account_platform.resource_grants g ON g.resource_id = r.id
    JOIN account_platform.couple_spaces s ON s.id = g.space_id
    JOIN account_platform.accounts a ON a.id = g.grantee_id
    LEFT JOIN account_platform.profiles p ON p.user_id = g.grantee_id
    WHERE r.id = p_resource
        AND r.owner_id = app_internal.session_actor(p_session_hash)
        AND g.revoked_at IS NULL
    ORDER BY g.granted_at, g.id;
$$;

CREATE FUNCTION app_internal.lock_shared_resource_edit(
    p_session_hash TEXT,
    p_space UUID,
    p_resource UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource account_platform.resources%ROWTYPE;
BEGIN
    actor := app_internal.lock_active_space_write(p_session_hash, p_space);
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_resource FOR UPDATE;
    IF NOT FOUND OR resource.deleted_at IS NOT NULL OR resource.access_mode <> 'standard' THEN
        RAISE EXCEPTION 'edit denied' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM account_platform.couple_memberships
        WHERE space_id = p_space AND account_id = resource.owner_id) THEN
        RAISE EXCEPTION 'edit denied' USING ERRCODE = '42501';
    END IF;
    IF actor <> resource.owner_id AND NOT EXISTS (SELECT 1 FROM account_platform.resource_grants
        WHERE resource_id = p_resource AND space_id = p_space AND grantee_id = actor
        AND revoked_at IS NULL AND role = 'editor') THEN
        RAISE EXCEPTION 'edit denied' USING ERRCODE = '42501';
    END IF;
    -- Serialize against grant/revoke and source-state mutations through commit.
    -- Does not authorize approval, seal, reveal, export or permission management.
    RETURN actor;
END;
$$;

CREATE FUNCTION app_internal.resource_actor_can_read(p_actor UUID, p_resource UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM account_platform.accounts a
        JOIN account_platform.resources r ON r.id = p_resource
        WHERE a.id = p_actor AND a.state = 'active'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND (r.owner_id = p_actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE g.resource_id = r.id AND g.grantee_id = p_actor AND g.revoked_at IS NULL
        AND g.role IN ('viewer', 'commenter', 'editor')
        AND (s.state = 'active' OR (s.state IN ('disconnecting', 'frozen')
        AND d.processing_until > statement_timestamp()))
    ))
    )
$$;

CREATE FUNCTION app_internal.resource_sharing_options(p_session_hash TEXT, p_resource UUID)
RETURNS TABLE(
    resource_version BIGINT,
    space_id UUID,
    recipient_id UUID,
    recipient_name TEXT,
    role TEXT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT r.version, s.id, recipient.account_id, p.display_name, policy.role
    FROM account_platform.resources r
    JOIN account_platform.couple_memberships own ON own.account_id = r.owner_id
    JOIN account_platform.couple_spaces s ON s.id = own.space_id AND s.state = 'active'
    JOIN account_platform.couple_memberships recipient ON recipient.space_id = s.id
        AND recipient.account_id <> r.owner_id
    JOIN account_platform.accounts account ON account.id = recipient.account_id
        AND account.state = 'active'
    LEFT JOIN account_platform.profiles p ON p.user_id = recipient.account_id
    JOIN app_internal.resource_role_policies policy ON policy.module = r.module
        AND policy.kind = r.kind
    WHERE r.id = p_resource AND r.owner_id = app_internal.session_actor(p_session_hash)
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND NOT EXISTS (SELECT 1 FROM account_platform.resource_grants g
        WHERE g.resource_id = r.id
        AND g.space_id = s.id AND g.grantee_id = recipient.account_id
        AND g.revoked_at IS NULL)
    ORDER BY s.id, recipient.account_id, policy.role;
$$;

CREATE FUNCTION app_internal.revoke_resource_grant(
    p_session_hash TEXT,
    p_command UUID,
    p_resource UUID,
    p_grant UUID,
    p_version BIGINT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    resource account_platform.resources%ROWTYPE;
    grant_row account_platform.resource_grants%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    revision BIGINT;
BEGIN
    IF p_command IS NULL OR p_resource IS NULL OR p_grant IS NULL OR p_version IS NULL
        OR p_version < 1 OR p_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'explicit revocation required' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO resource FROM account_platform.resources WHERE id = p_resource
        AND owner_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(p_resource::TEXT || ':' || p_grant::TEXT || ':' ||
        p_version::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'permission.revoke'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO grant_row FROM account_platform.resource_grants WHERE id = p_grant
        AND resource_id = p_resource FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF resource.version <> p_version OR grant_row.revoked_at IS NOT NULL THEN
        RAISE EXCEPTION 'permission conflict' USING ERRCODE = '23505';
    END IF;
    UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
        WHERE id = p_grant;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_resource
        RETURNING version INTO revision;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'permission.revoke', fingerprint, p_grant);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'permission.revoke', p_resource);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', p_resource, revision, 'permission.revoked');
    RETURN p_grant;
END;
$$;

CREATE FUNCTION app_internal.inspect_effective_resource_access(
    p_session_hash TEXT,
    p_resource UUID
)
RETURNS TABLE(
    resource_id UUID,
    resource_version BIGINT,
    module TEXT,
    kind TEXT,
    access_mode TEXT,
    role TEXT,
    space_state TEXT,
    is_frozen BOOLEAN,
    base_read_allowed BOOLEAN,
    read_reason TEXT,
    can_view BOOLEAN,
    can_edit BOOLEAN,
    can_comment BOOLEAN,
    can_react BOOLEAN,
    can_download BOOLEAN,
    can_share BOOLEAN,
    can_export BOOLEAN,
    can_restore BOOLEAN,
    requires_domain_policy BOOLEAN,
    linked_resources_independent BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH caller AS (
        SELECT app_internal.session_actor(p_session_hash) AS actor
    ),
        inspected AS (
        -- Select role and governing space_state from the SAME winning grant row
        -- so a Frozen Space's editor role can never be paired with an Active Space.
        SELECT
        r.*,
        caller.actor,
        app_internal.can_read_resource(p_session_hash, r.id) AS readable,
        CASE
        WHEN r.owner_id = caller.actor THEN 'owner'
        ELSE chosen.role
        END AS effective_role,
        CASE
        WHEN r.owner_id = caller.actor THEN owner_space.space_state
        ELSE chosen.space_state
        END AS governing_space_state
        FROM account_platform.resources r
        CROSS JOIN caller
        LEFT JOIN LATERAL (
        SELECT g.role, s.state AS space_state
        FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE r.owner_id <> caller.actor
        AND g.resource_id = r.id
        AND g.grantee_id = caller.actor
        AND g.revoked_at IS NULL
        AND g.role IN ('editor', 'commenter', 'viewer')
        AND (
        s.state = 'active'
        OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > statement_timestamp())
    )
        ORDER BY
        (s.state = 'active') DESC,
        CASE g.role WHEN 'editor' THEN 1 WHEN 'commenter' THEN 2 ELSE 3 END,
        g.id
        LIMIT 1
    ) chosen ON TRUE
        LEFT JOIN LATERAL (
        SELECT s.state AS space_state
        FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE r.owner_id = caller.actor
        AND g.resource_id = r.id
        AND g.revoked_at IS NULL
        ORDER BY (s.state <> 'active') DESC, g.granted_at DESC, g.id
        LIMIT 1
    ) owner_space ON TRUE
        WHERE r.id = p_resource AND caller.actor IS NOT NULL
    ),
        computed AS (
        SELECT
        r.*,
        (r.governing_space_state IS NOT NULL AND r.governing_space_state <> 'active') AS frozen,
        (r.readable AND r.deleted_at IS NULL AND r.access_mode <> 'conditional') AS allow_view
        FROM inspected r
        WHERE r.owner_id = r.actor OR r.readable
    )
    SELECT
    c.id AS resource_id,
        c.version AS resource_version,
        c.module,
        c.kind,
        c.access_mode,
        c.effective_role AS role,
        c.governing_space_state AS space_state,
        c.frozen AS is_frozen,
        c.readable AS base_read_allowed,
        CASE
    WHEN c.deleted_at IS NOT NULL THEN 'source_deleted'
    WHEN c.access_mode = 'conditional' THEN 'domain_conditions_required'
    WHEN c.readable THEN 'base_acl_allowed'
    ELSE 'denied'
    END AS read_reason,
        c.allow_view AS can_view,
        (c.allow_view AND NOT c.frozen AND c.effective_role IN ('owner', 'editor')) AS can_edit,
        (c.allow_view AND NOT c.frozen AND c.effective_role IN ('owner', 'editor', 'commenter')) AS
        can_comment,
        (c.allow_view AND NOT c.frozen AND c.effective_role IN ('owner', 'editor', 'commenter')) AS
        can_react,
        -- Download and export are fail-closed (never inferred from generic grantee roles).
    (c.allow_view AND c.effective_role = 'owner') AS can_download,
        (c.owner_id = c.actor AND c.deleted_at IS NULL AND NOT c.frozen
        AND c.access_mode = 'standard') AS can_share,
        (c.allow_view AND c.effective_role = 'owner') AS can_export,
        (c.owner_id = c.actor AND c.deleted_at IS NOT NULL AND NOT c.frozen) AS can_restore,
        -- Publish, RSVP, Approval, Mutual Completion, Seal, Reveal require domain-specific checks.
    (c.module IN ('M01', 'M05', 'M06', 'M07', 'M08', 'M09') OR c.access_mode = 'conditional') AS
        requires_domain_policy,
        TRUE AS linked_resources_independent
    FROM computed c;
$$;

CREATE FUNCTION app_internal.inspect_resource_access(p_session_hash TEXT, p_resource UUID)
RETURNS TABLE(
    resource_id UUID,
    resource_version BIGINT,
    role TEXT,
    base_read_allowed BOOLEAN,
    read_reason TEXT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH caller AS (SELECT app_internal.session_actor(p_session_hash) AS actor),
        inspected AS (
        SELECT r.*, caller.actor, app_internal.can_read_resource(p_session_hash, r.id) AS readable
        FROM account_platform.resources r CROSS JOIN caller
        WHERE r.id = p_resource AND caller.actor IS NOT NULL
    )
    SELECT r.id, r.version,
        CASE WHEN r.owner_id = r.actor THEN 'owner' ELSE (
        SELECT g.role FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s
        ON s.id = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE g.resource_id = r.id AND g.grantee_id = r.actor AND g.revoked_at IS NULL
        AND g.role IN ('editor', 'commenter', 'viewer')
        AND (s.state = 'active' OR (s.state IN ('disconnecting', 'frozen')
        AND d.processing_until > statement_timestamp()))
        ORDER BY CASE g.role WHEN 'editor' THEN 1 WHEN 'commenter' THEN 2
        ELSE 3 END, g.id LIMIT 1
    ) END,
        r.readable,
        CASE WHEN r.deleted_at IS NOT NULL THEN 'source_deleted'
    WHEN r.access_mode = 'conditional' THEN 'domain_conditions_required'
    WHEN r.readable THEN 'base_acl_allowed' ELSE 'denied' END
    FROM inspected r WHERE r.owner_id = r.actor OR r.readable;
$$;

CREATE FUNCTION app_internal.visible_resource_links(p_session_hash TEXT, p_source UUID)
RETURNS TABLE(target_id UUID, module TEXT, kind TEXT, relation TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT r.id, r.module, r.kind, l.relation
    FROM account_platform.resource_links l JOIN account_platform.resources r ON r.id = l.target_id
    WHERE l.source_id = p_source
        AND app_internal.can_read_resource(p_session_hash, p_source)
        AND app_internal.can_read_resource(p_session_hash, l.target_id)
    ORDER BY r.id, l.relation;
$$;
