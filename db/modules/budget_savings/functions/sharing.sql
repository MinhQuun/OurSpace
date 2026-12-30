-- Budget Savings / Sharing

CREATE FUNCTION budget_savings.change_space(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    space_key UUID := (q->>'id')::UUID;
    s budget_savings.spaces;
    r account_platform.resources;
    g account_platform.resource_grants;
    prior JSONB;
    opt record;
BEGIN
    IF op = 'space.create' THEN
        IF NULLIF(btrim(COALESCE(q->>'title', '')), '') IS NULL THEN
            RAISE EXCEPTION 'invalid title' USING ERRCODE = '22023';
        END IF;
        space_key := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (space_key, 'M07', 'space', actor);
        INSERT INTO budget_savings.spaces(id, title, kind, default_currency, state)
        VALUES (space_key, btrim(q->>'title'), 'private', COALESCE(NULLIF(q->>'defaultCurrency', ''),
            'VND'), 'active');
    ELSE
        SELECT * INTO r FROM account_platform.resources WHERE id = space_key
            AND module = 'M07'
            AND kind = 'space' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR r.owner_id <> actor THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO STRICT s FROM budget_savings.spaces WHERE id = space_key FOR UPDATE;
        IF r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
        SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id = space_key
            AND revoked_at IS NULL FOR SHARE;
        prior := jsonb_build_object('title', s.title, 'kind', s.kind, 'state', s.state, 'grant', g.id,
            'version', r.version);
        IF op = 'space.grant' AND g.id IS NULL THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, space_key)
            WHERE role = q->>'role' AND space_id = (q->>'space')::UUID
                AND recipient_id = (q->>'recipient')::UUID;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), space_key, opt.space_id,
                opt.recipient_id, opt.role, r.version, TRUE);
            UPDATE budget_savings.spaces SET kind = 'shared', updated_at = clock_timestamp()
                WHERE id = space_key;
        ELSIF op = 'space.revoke' AND g.id IS NOT NULL AND g.id = (q->>'grant')::UUID THEN
            PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), space_key, g.id, r.version,
                TRUE);
            UPDATE budget_savings.spaces SET kind = 'private', updated_at = clock_timestamp()
                WHERE id = space_key;
        ELSIF op = 'space.archive' AND s.state = 'active' THEN
            UPDATE budget_savings.spaces SET state = 'archived', updated_at = clock_timestamp()
                WHERE id = space_key;
            UPDATE account_platform.resources SET version = version+1
                WHERE id = space_key;
        ELSE
            RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
        END IF;
    END IF;
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
        before_value, after_value)
    SELECT cmd, space_key, actor, op, COALESCE(NULLIF(btrim(COALESCE(q->>'reason', '')), ''), op),
        prior,
        jsonb_build_object('title', sp.title, 'kind', sp.kind, 'state', sp.state, 'version', res.version,
        'grant', (SELECT id FROM account_platform.resource_grants WHERE resource_id = space_key
        AND revoked_at IS NULL))
    FROM budget_savings.spaces sp JOIN account_platform.resources res ON res.id = sp.id
        WHERE sp.id = space_key;
    RETURN space_key;
END
$$;

CREATE FUNCTION budget_savings.check_space_policy(p_space_id UUID, p_allow_legacy BOOLEAN)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    cs account_platform.couple_spaces;
    disc account_platform.space_disconnects;
    live_members INTEGER;
BEGIN
    -- Serialize with account state changes, including the FX creation path.
    PERFORM a.id FROM account_platform.couple_memberships m
    JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
    WHERE m.space_id = p_space_id ORDER BY a.id FOR SHARE OF a;
    GET DIAGNOSTICS live_members = ROW_COUNT;
    IF live_members <> 2 THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO cs FROM account_platform.couple_spaces WHERE id = p_space_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cs.state = 'active' THEN
        RETURN;
    END IF;
    IF cs.state IN ('closed', 'archived') THEN
        RAISE EXCEPTION 'policy_blocked: OP-03 closed space' USING ERRCODE = '42501';
    END IF;
    -- disconnecting or frozen: DEC-03.A1 allows 30-day legacy reconciliation only.
    SELECT * INTO disc FROM account_platform.space_disconnects
    WHERE space_id = p_space_id ORDER BY initiated_at DESC LIMIT 1;
    IF disc.initiated_at IS NULL OR clock_timestamp() >= disc.processing_until
        OR clock_timestamp() >= disc.initiated_at + INTERVAL '30 days' THEN
        RAISE EXCEPTION 'policy_blocked: OP-03 grace window expired'
            USING ERRCODE = '42501';
    END IF;
    IF NOT p_allow_legacy THEN
        RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
    END IF;
END
$$;

CREATE FUNCTION budget_savings.export_rows(h TEXT, requested TEXT)
RETURNS TABLE(item JSONB, fingerprint TEXT)
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH context AS MATERIALIZED (
        SELECT app_internal.read_budget_savings_0361(h, '{"view":"workspace"}') w,
        app_internal.session_actor(h) actor
    ), entries AS (
        SELECT group_name, entry, actor,
        CASE WHEN group_name IN ('refunds', 'adjustments', 'settlements')
        THEN (entry->>'expenseId')::UUID ELSE (entry->>'id')::UUID END parent
        FROM context CROSS JOIN unnest(ARRAY['expenses', 'funds', 'budgets', 'recurring',
        'fxSnapshots',
        'refunds', 'adjustments', 'settlements']) group_name
        CROSS JOIN LATERAL jsonb_array_elements(w->group_name) entry
    ), eligible AS (
        SELECT group_name, entry, g.id grant_id, p.revision,
        CASE group_name
        WHEN 'expenses' THEN jsonb_build_object(
        'payments', (SELECT COALESCE(jsonb_agg(x-'accountId'), '[]')
        FROM jsonb_array_elements(entry->'payments') x),
        'allocations', (SELECT COALESCE(jsonb_agg(x-'accountId'), '[]')
        FROM jsonb_array_elements(entry->'allocations') x))
        WHEN 'funds' THEN jsonb_build_object('movements', (
        SELECT COALESCE(jsonb_agg(x-'expense'-'canConfirm'), '[]')
        FROM jsonb_array_elements(entry->'movements') x))
        WHEN 'recurring' THEN jsonb_build_object('candidates', (
        SELECT COALESCE(jsonb_agg(x-'expenseId'-'expenseStatus'), '[]')
        FROM jsonb_array_elements(entry->'candidates') x))
        ELSE '{}'::JSONB END children
        FROM entries
        LEFT JOIN account_platform.resources r ON r.id = parent AND r.deleted_at IS NULL
        AND r.module = 'M07'
        LEFT JOIN account_platform.resource_grants g ON g.resource_id = r.id
        AND g.revoked_at IS NULL
        LEFT JOIN budget_savings.export_permissions p ON p.grant_id = g.id
        LEFT JOIN account_platform.couple_spaces cs ON cs.id = g.space_id
        LEFT JOIN budget_savings.settlements st ON group_name = 'settlements'
        AND st.id = (entry->>'id')::UUID
        WHERE (group_name <> 'settlements' OR EXISTS (
        SELECT FROM account_platform.couple_spaces s WHERE s.id = st.space_id
        AND s.state = 'active'))
        AND ((requested = 'personal' AND group_name = 'fxSnapshots')
        OR (requested = 'shared' AND group_name = 'settlements' AND st.expense_id IS NULL)
        OR (app_internal.can_read_resource(h, r.id) AND (
        (requested = 'personal' AND r.owner_id = actor AND g.id IS NULL
        AND group_name <> 'settlements')
        OR (requested = 'shared' AND cs.state = 'active'
        AND (r.owner_id = actor OR (g.grantee_id = actor AND p.allowed))))))
    ), projected AS (
        SELECT jsonb_build_object('kind', group_name) || children ||
        (SELECT jsonb_object_agg(k, v) FROM jsonb_each(entry) f(k, v)
        WHERE k = ANY(ARRAY['id', 'title', 'status', 'state', 'amount', 'netAmount', 'currency',
        'spentOn', 'categoryLabel',
        'version', 'refundStatus', 'splitMethod', 'confirmedAt', 'history', 'target', 'balance',
        'opening', 'deadline',
        'limitAmount', 'periodStart', 'periodEnd', 'scope', 'timezone', 'cadence', 'anchorDate',
        'rate', 'effectiveDate',
        'baseCurrency', 'quoteCurrency', 'sourceLabel', 'method', 'expenseId', 'refundedOn',
        'adjustedOn', 'deltaAmount',
        'settledOn', 'senderMine', 'receivedAmount', 'receivedCurrency', 'fxRate', 'fxFee',
        'fxRemainder', 'fxSource',
        'fxEffectiveDate', 'reason', 'createdAt', 'decidedAt', 'refundedToMine'])) payload, grant_id,
        revision
        FROM eligible
    )
    SELECT payload, encode(sha256(convert_to(jsonb_build_array(payload, grant_id, revision)::TEXT,
        'UTF8')), 'hex')
    FROM projected
$$;

CREATE FUNCTION budget_savings.shared_export_allowed(actor UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (SELECT FROM account_platform.couple_memberships m
        JOIN account_platform.couple_spaces cs ON cs.id = m.space_id
        AND cs.state = 'active'
        WHERE m.account_id = actor AND budget_savings.members_active(cs.id))
$$;

CREATE FUNCTION budget_savings.space_details(h TEXT, s budget_savings.spaces)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', s.id,
        'title', s.title,
        'kind', s.kind,
        'defaultCurrency', s.default_currency,
        'state', s.state,
        'version', r.version,
        'updatedAt', s.updated_at,
        'owner', r.owner_id = a.actor,
        'shared', g.id IS NOT NULL,
        'grantId', CASE WHEN r.owner_id = a.actor THEN g.id END,
        'partner', CASE WHEN r.owner_id = a.actor AND g.id IS NULL THEN (
        SELECT jsonb_build_object('recipient', recipient_id, 'space', space_id, 'name',
        recipient_name)
        FROM app_internal.resource_sharing_options(h, s.id) WHERE role = 'viewer' LIMIT 1) END
    )
    FROM account_platform.resources r
    CROSS JOIN (SELECT app_internal.session_actor(h) actor) a
    LEFT JOIN account_platform.resource_grants g ON g.resource_id = r.id
        AND g.revoked_at IS NULL
    WHERE r.id = s.id AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, r.id)
$$;
