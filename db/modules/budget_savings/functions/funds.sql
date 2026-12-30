-- Budget Savings / Funds

CREATE FUNCTION app_internal.apply_money_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    cmd UUID := gen_random_uuid();
    rev BIGINT;
BEGIN
    IF OLD.state = NEW.state THEN
        RETURN NEW;
    END IF;
    IF OLD.state <> 'trashed' OR NEW.state NOT IN ('restored', 'purged')
        OR (NEW.state = 'restored' AND clock_timestamp() >= OLD.expires_at)
        OR (NEW.state = 'purged' AND clock_timestamp() < GREATEST(OLD.expires_at, OLD.trashed_at+
        INTERVAL '720 hours')) THEN
        RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
    END IF;
    SELECT version INTO rev FROM account_platform.resources
    WHERE id = OLD.source_id AND module = 'M07' AND kind = 'expense'
        AND owner_id = OLD.owner_id AND deleted_at IS NOT NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'unavailable' USING ERRCODE = '23505';
    END IF;
    IF NEW.state = 'restored' THEN
        UPDATE account_platform.resources SET version = version+1, deleted_at = NULL
            WHERE id = OLD.source_id;
        UPDATE budget_savings.expenses SET updated_at = clock_timestamp()
            WHERE id = OLD.source_id;
        INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version,
            decision, reason, decided_at)
        SELECT expense_id, beneficiary_id, rev+1, decision, reason, decided_at
        FROM budget_savings.expense_approvals WHERE expense_id = OLD.source_id
            AND expense_version = rev-1;
    END IF;
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
        before_value, after_value)
    VALUES (cmd, OLD.source_id, OLD.owner_id, 'trash.' || NEW.state, 'M10 Trash',
        jsonb_build_object('state', OLD.state, 'version', rev),
        jsonb_build_object('state', NEW.state, 'version', CASE WHEN NEW.state = 'restored' THEN rev+
        1 ELSE rev END));
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (OLD.owner_id, cmd, 'M07', 'trash.' || NEW.state,
        encode(sha256(convert_to(jsonb_build_array(OLD.id, NEW.state)::TEXT, 'UTF8')), 'hex'), OLD.source_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), OLD.owner_id, cmd, 'M07', 'trash.' || NEW.state, OLD.source_id);
    RETURN NEW;
END
$$;

CREATE FUNCTION budget_savings.change_fund(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    fund_key UUID := (q->>'id')::UUID;
    orig_id UUID := NULLIF(q->>'movement', '')::UUID;
    rev_target UUID;
BEGIN
    IF op = 'fund.correct_movement' AND fund_key IS NOT NULL AND orig_id IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resources
        WHERE id = fund_key AND module = 'M07' AND kind = 'fund' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR app_internal.can_read_resource(h, fund_key) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF EXISTS (
            SELECT 1 FROM budget_savings.movements
            WHERE fund_id = fund_key AND reverses_movement_id = orig_id
            AND decision IN ('pending', 'confirmed')
        ) THEN
            RAISE EXCEPTION 'conflict: movement already reversed' USING ERRCODE = '40001';
        END IF;
    ELSIF op = 'fund.confirm' AND fund_key IS NOT NULL AND orig_id IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resources
        WHERE id = fund_key AND module = 'M07' AND kind = 'fund' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR app_internal.can_read_resource(h, fund_key) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT reverses_movement_id INTO rev_target FROM budget_savings.movements
        WHERE id = orig_id AND fund_id = fund_key AND decision = 'pending' FOR UPDATE;
        IF rev_target IS NOT NULL AND EXISTS (
            SELECT 1 FROM budget_savings.movements
            WHERE reverses_movement_id = rev_target AND id <> orig_id
            AND decision IN ('confirmed')
        ) THEN
            RAISE EXCEPTION 'conflict: movement already reversed' USING ERRCODE = '40001';
        END IF;
    END IF;
    RETURN budget_savings.change_fund_0358(h, actor, cmd, q);
EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION 'conflict: movement already reversed' USING ERRCODE = '40001';
    END
$$;

CREATE FUNCTION budget_savings.change_fund_0358(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    fund_key UUID := (q->>'id')::UUID;
    space_ref UUID := NULLIF(q->>'spaceId', '')::UUID;
    source UUID := (q->>'source')::UUID;
    reason TEXT := btrim(COALESCE(q->>'reason', ''));
    f budget_savings.funds;
    r account_platform.resources;
    g account_platform.resource_grants;
    m budget_savings.movements;
    orig budget_savings.movements;
    prior JSONB;
    amt NUMERIC;
    opt record;
BEGIN
    IF op = 'fund.create' THEN
        IF space_ref IS NOT NULL AND NOT EXISTS (
            SELECT FROM budget_savings.spaces sp JOIN account_platform.resources sr ON sr.id = sp.id
            WHERE sp.id = space_ref AND sr.deleted_at IS NULL AND sp.state = 'active'
            AND sr.owner_id = actor
        ) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        fund_key := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (fund_key, 'M07', 'fund', actor);
        INSERT INTO budget_savings.funds(id, space_id, title, currency, opening, target, deadline,
            state)
        VALUES (fund_key, space_ref, btrim(q->>'title'), q->>'currency',
            budget_savings.amount(COALESCE(q->'opening', '"0"'), q->>'currency'),
            budget_savings.amount(q->'target', q->>'currency'), NULLIF(q->>'deadline', '')::DATE,
            CASE WHEN q->>'state' = 'draft' THEN 'draft' ELSE 'active' END);
    ELSE
        SELECT * INTO r FROM account_platform.resources WHERE id = fund_key
            AND module = 'M07'
            AND kind = 'fund' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR app_internal.can_read_resource(h, fund_key) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO STRICT f FROM budget_savings.funds WHERE id = fund_key FOR UPDATE;
        SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id = fund_key
            AND revoked_at IS NULL FOR SHARE;
        IF g.id IS NOT NULL AND op <> 'fund.revoke' THEN
            PERFORM 1 FROM account_platform.couple_spaces WHERE id = g.space_id
                AND state = 'active' FOR SHARE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
            END IF;
        END IF;
        IF actor <> r.owner_id AND (g.grantee_id IS DISTINCT FROM actor
            OR g.role IS DISTINCT FROM 'editor'
            OR op NOT IN ('fund.propose', 'fund.correct_movement', 'fund.confirm', 'fund.reject',
            'fund.cancel')) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
        prior := budget_savings.summary(f) || jsonb_build_object('grant', g.id, 'version', r.version);
        IF op = 'fund.grant' AND g.id IS NULL THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, fund_key)
            WHERE role = q->>'role' AND space_id = (q->>'space')::UUID
                AND recipient_id = (q->>'recipient')::UUID;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), fund_key, opt.space_id,
                opt.recipient_id, opt.role, r.version, TRUE);
        ELSIF op = 'fund.revoke' AND g.id IS NOT NULL AND g.id = (q->>'grant')::UUID THEN
            PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), fund_key, g.id, r.version,
                TRUE);
        ELSIF op IN ('fund.link', 'fund.unlink') THEN
            PERFORM 1 FROM account_platform.resources s WHERE s.id = source
                AND s.owner_id = actor
                AND ((s.module = 'M06' AND s.kind = 'goal') OR (s.module = 'M04'
                AND s.kind = 'trip'))
                AND s.deleted_at IS NULL AND app_internal.can_read_resource(h, source) FOR UPDATE;
            IF NOT FOUND OR EXISTS (SELECT FROM account_platform.resource_grants rg
                JOIN account_platform.couple_spaces cs ON cs.id = rg.space_id
                WHERE rg.resource_id = source AND rg.revoked_at IS NULL
                AND cs.state <> 'active') THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            IF op = 'fund.link' THEN
                INSERT INTO budget_savings.fund_links VALUES (source, fund_key, actor)
                ON CONFLICT (source_id) DO UPDATE SET fund_id = EXCLUDED.fund_id, actor_id =
                    EXCLUDED.actor_id
                WHERE budget_savings.fund_links.fund_id = EXCLUDED.fund_id;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'already linked' USING ERRCODE = '40001';
                END IF;
            ELSE
                DELETE FROM budget_savings.fund_links WHERE source_id = source
                    AND fund_id = fund_key;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
                END IF;
            END IF;
        ELSIF op = 'fund.state' AND (
            (q->>'state' = 'active' AND f.state IN ('paused', 'draft'))
            OR
            (q->>'state' = 'paused' AND f.state = 'active') OR
            (q->>'state' = 'completed' AND f.state = 'active' AND (prior->>'balance')::NUMERIC >= f.target)
            OR
            (q->>'state' = 'cancelled' AND f.state IN ('draft', 'active', 'paused'))
            OR
            (q->>'state' = 'archived' AND f.state <> 'archived')) THEN
            UPDATE budget_savings.funds SET state = q->>'state' WHERE id = fund_key;
        ELSIF op = 'fund.propose' AND f.state = 'active' THEN
            amt := budget_savings.amount(q->'amount', f.currency);
            IF q->>'currency' IS DISTINCT FROM f.currency OR
            (q->>'kind' <> 'adjustment' AND amt <= 0) OR
            (q->>'kind' IN ('adjustment', 'target') AND reason = '')
                OR
            (q->>'kind' = 'withdrawal' AND amt > (prior->>'balance')::NUMERIC) THEN
                RAISE EXCEPTION 'invalid amount' USING ERRCODE = '22023';
            END IF;
            IF q->>'expense' IS NOT NULL THEN
                PERFORM 1 FROM budget_savings.expenses e JOIN account_platform.resources er ON er.id
                    = e.id
                WHERE e.id = (q->>'expense')::UUID AND er.deleted_at IS NULL
                    AND e.currency = f.currency
                    AND e.status = 'confirmed' AND q->>'kind' = 'withdrawal'
                    AND app_internal.can_read_resource(h, e.id)
                FOR SHARE OF er, e;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
                END IF;
            END IF;
            INSERT INTO budget_savings.movements(id, fund_id, requested_by, approver, kind, amount,
                reason, grant_id, expense_id)
            VALUES (gen_random_uuid(), fund_key, actor, CASE WHEN g.role = 'editor'
                AND actor = r.owner_id
                THEN g.grantee_id ELSE r.owner_id END, q->>'kind',
                CASE WHEN q->>'kind' = 'withdrawal' THEN -amt ELSE amt END, reason, g.id, (q->>
                'expense')::UUID)
            RETURNING * INTO m;
        ELSIF op = 'fund.correct_movement' AND f.state = 'active' THEN
            IF reason = '' THEN
                RAISE EXCEPTION 'reason required' USING ERRCODE = '22023';
            END IF;
            SELECT * INTO orig FROM budget_savings.movements
            WHERE id = (q->>'movement')::UUID AND fund_id = fund_key
                AND decision = 'confirmed' AND kind <> 'target' FOR SHARE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'movement unavailable' USING ERRCODE = '22023';
            END IF;
            IF (prior->>'balance')::NUMERIC - orig.amount < 0 THEN
                RAISE EXCEPTION 'invalid balance' USING ERRCODE = '22023';
            END IF;
            INSERT INTO budget_savings.movements(id, fund_id, requested_by, approver, kind, amount,
                reason, grant_id, reverses_movement_id)
            VALUES (gen_random_uuid(), fund_key, actor, CASE WHEN g.role = 'editor'
                AND actor = r.owner_id
                THEN g.grantee_id ELSE r.owner_id END, 'adjustment', -orig.amount, reason, g.id,
                orig.id)
            RETURNING * INTO m;
        ELSIF op IN ('fund.confirm', 'fund.reject', 'fund.cancel') THEN
            SELECT * INTO m FROM budget_savings.movements WHERE fund_id = fund_key
                AND id = (q->>'movement')::UUID
                AND decision = 'pending' FOR UPDATE;
            IF NOT FOUND OR (op = 'fund.cancel' AND m.requested_by <> actor)
                OR
            (op <> 'fund.cancel' AND (actor <> m.approver OR m.grant_id IS DISTINCT
                FROM g.id)) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            IF op = 'fund.confirm' THEN
                IF f.state <> 'active' OR (m.kind <> 'target' AND (prior->>'balance')::NUMERIC + m.amount
                    < 0) THEN
                    RAISE EXCEPTION 'invalid balance' USING ERRCODE = '22023';
                END IF;
                IF m.kind = 'target' THEN
                    IF m.amount <= 0 THEN
                        RAISE EXCEPTION 'invalid amount' USING ERRCODE = '22023';
                    END IF;
                    UPDATE budget_savings.funds SET target = m.amount
                        WHERE id = fund_key;
                END IF;
            END IF;
            UPDATE budget_savings.movements SET decision = CASE op
                WHEN 'fund.confirm' THEN 'confirmed'
            WHEN 'fund.reject' THEN 'rejected' ELSE 'cancelled' END, decided_at = clock_timestamp()
            WHERE id = m.id RETURNING * INTO m;
        ELSE
            RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
        END IF;
        IF op NOT IN ('fund.grant', 'fund.revoke') THEN
            UPDATE account_platform.resources SET version = version+1
                WHERE id = fund_key;
        END IF;
        UPDATE budget_savings.funds SET updated_at = clock_timestamp()
            WHERE id = fund_key;
    END IF;
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
        before_value, after_value)
    SELECT cmd, fund_key, actor, op, COALESCE(NULLIF(reason, ''), NULLIF(m.reason, ''), op), prior,
        budget_savings.summary(s) || jsonb_build_object('version', res.version, 'movement', m.id,
        'source', source, 'decision', m.decision, 'grant', (SELECT id
        FROM account_platform.resource_grants
        WHERE resource_id = fund_key AND revoked_at IS NULL))
    FROM budget_savings.funds s JOIN account_platform.resources res ON res.id = s.id
        WHERE s.id = fund_key;
    RETURN fund_key;
END
$$;

CREATE FUNCTION budget_savings.compute_balances(h TEXT)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    pair_id UUID;
BEGIN
    IF actor IS NULL THEN
        RETURN '[]'::JSONB;
    END IF;
    SELECT cs.id INTO pair_id
    FROM account_platform.couple_memberships am
    JOIN account_platform.couple_spaces cs ON cs.id = am.space_id
    WHERE am.account_id = actor
    ORDER BY (cs.state = 'active') DESC, cs.created_at DESC
    LIMIT 1;
    IF pair_id IS NULL THEN
        RETURN '[]'::JSONB;
    END IF;
    RETURN budget_savings.compute_balances_for_space(h, pair_id);
END;
$$;

CREATE FUNCTION budget_savings.compute_balances_for_space(h TEXT, p_space_id UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    partner UUID;
    curr TEXT;
    currencies JSONB := '[]'::JSONB;
    lines JSONB;
    confirmed_in NUMERIC;
    confirmed_out NUMERIC;
    pending_in NUMERIC;
    pending_out NUMERIC;
    obligations_in NUMERIC;
    obligations_out NUMERIC;
    net_val NUMERIC;
    scale INTEGER;
    e_rec record;
    excess_a NUMERIC;
BEGIN
    IF actor IS NULL OR p_space_id IS NULL THEN
        RETURN '[]'::JSONB;
    END IF;
    SELECT pm.account_id INTO partner
    FROM account_platform.couple_memberships am
    JOIN account_platform.couple_spaces cs ON cs.id = am.space_id
    JOIN account_platform.couple_memberships pm ON pm.space_id = cs.id
        AND pm.account_id <> actor
    WHERE am.account_id = actor AND cs.id = p_space_id
    LIMIT 1;
    IF partner IS NULL THEN
        RETURN '[]'::JSONB;
    END IF;

    FOR curr IN
    SELECT DISTINCT c FROM (
        SELECT e.currency AS c FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id = e.id
        WHERE r.deleted_at IS NULL AND e.status = 'confirmed' AND budget_savings.debt_visible(h, e.id,
        p_space_id)
        AND (EXISTS (SELECT 1 FROM budget_savings.expense_allocations al
        WHERE al.expense_id = e.id AND al.account_id = partner)
        OR EXISTS (SELECT 1 FROM budget_savings.expense_payments p
        WHERE p.expense_id = e.id AND p.payer_id = partner))
        UNION
        SELECT s.currency FROM budget_savings.settlements s
        WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s)
    ) q ORDER BY c
    LOOP
        scale := budget_savings.currency_scale(curr);
        lines := '[]'::JSONB;
        obligations_in := 0;
        obligations_out := 0;

        FOR e_rec IN
        SELECT e.id, e.title, e.spent_on, e.amount
        FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id = e.id
        WHERE r.deleted_at IS NULL AND e.status = 'confirmed' AND e.currency = curr
            AND budget_savings.debt_visible(h, e.id, p_space_id)
            AND (EXISTS (SELECT 1 FROM budget_savings.expense_allocations al
            WHERE al.expense_id = e.id AND al.account_id = partner)
            OR EXISTS (SELECT 1 FROM budget_savings.expense_payments p
            WHERE p.expense_id = e.id AND p.payer_id = partner))
        ORDER BY e.spent_on, e.id
        LOOP
            excess_a := budget_savings.expense_position(e_rec.id, actor);
            IF excess_a > 0 THEN
                obligations_in := obligations_in + excess_a;
                lines := lines || jsonb_build_object(
                    'expenseId', e_rec.id, 'title', e_rec.title, 'spentOn', e_rec.spent_on,
                    'direction', 'partner_owes_me', 'amount', round(excess_a, scale)::TEXT,
                    'remaining', round(budget_savings.expense_remaining(e_rec.id, actor, p_space_id),
                    scale)::TEXT,
                    'netExpense', round(budget_savings.expense_net_amount(e_rec.id), scale)::TEXT
                );
            ELSIF excess_a < 0 THEN
                obligations_out := obligations_out + (-excess_a);
                lines := lines || jsonb_build_object(
                    'expenseId', e_rec.id, 'title', e_rec.title, 'spentOn', e_rec.spent_on,
                    'direction', 'i_owe_partner', 'amount', round(-excess_a, scale)::TEXT,
                    'remaining', round(budget_savings.expense_remaining(e_rec.id, actor, p_space_id),
                    scale)::TEXT,
                    'netExpense', round(budget_savings.expense_net_amount(e_rec.id), scale)::TEXT
                );
            END IF;
        END LOOP;

        SELECT COALESCE(sum(s.amount), 0) INTO confirmed_in FROM budget_savings.settlements s
        WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s)
            AND s.currency = curr AND s.status = 'confirmed' AND s.sender_id = partner
            AND s.receiver_id = actor;
        SELECT COALESCE(sum(s.amount), 0) INTO confirmed_out FROM budget_savings.settlements s
        WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s)
            AND s.currency = curr AND s.status = 'confirmed' AND s.sender_id = actor
            AND s.receiver_id = partner;
        SELECT COALESCE(sum(s.amount), 0) INTO pending_in FROM budget_savings.settlements s
        WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s)
            AND s.currency = curr AND s.status = 'pending' AND s.sender_id = partner
            AND s.receiver_id = actor;
        SELECT COALESCE(sum(s.amount), 0) INTO pending_out FROM budget_savings.settlements s
        WHERE s.space_id = p_space_id AND budget_savings.settlement_visible(h, s)
            AND s.currency = curr AND s.status = 'pending' AND s.sender_id = actor
            AND s.receiver_id = partner;

        net_val := (obligations_in - obligations_out) - (confirmed_in - confirmed_out);

        currencies := currencies || jsonb_build_object(
            'spaceId', p_space_id,
            'currency', curr,
            'obligationsIn', round(obligations_in, scale)::TEXT,
            'obligationsOut', round(obligations_out, scale)::TEXT,
            'settlementsConfirmedIn', round(confirmed_in, scale)::TEXT,
            'settlementsConfirmedOut', round(confirmed_out, scale)::TEXT,
            'settlementsPendingIn', round(pending_in, scale)::TEXT,
            'settlementsPendingOut', round(pending_out, scale)::TEXT,
            'net', round(net_val, scale)::TEXT,
            'direction', CASE WHEN net_val > 0 THEN 'partner_owes_me'
            WHEN net_val < 0 THEN 'i_owe_partner' ELSE 'settled' END,
            'lines', lines
        );
    END LOOP;
    RETURN currencies;
END;
$$;

CREATE FUNCTION budget_savings.fund_details(h TEXT, f budget_savings.funds)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT budget_savings.summary(f) || jsonb_build_object(
        'id', f.id, 'title', f.title, 'spaceId', CASE WHEN app_internal.can_read_resource(h, f.space_id)
        THEN f.space_id END, 'opening', f.opening::TEXT, 'deadline', f.deadline,
        'version', r.version, 'owner', r.owner_id = a.actor,
        'editable', r.owner_id = a.actor OR COALESCE(g.role = 'editor', FALSE),
        'shared', g.id IS NOT NULL, 'grantId', CASE WHEN r.owner_id = a.actor THEN g.id END,
        'partner', CASE WHEN r.owner_id = a.actor AND g.id IS NULL THEN (
        SELECT jsonb_build_object('recipient', recipient_id, 'space', space_id, 'name',
        recipient_name)
        FROM app_internal.resource_sharing_options(h, f.id) WHERE role = 'editor' LIMIT 1) END,
        'contributorTotals', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'mine', c.requested_by = a.actor,
        'contributed', c.contributed::TEXT,
        'withdrawn', c.withdrawn::TEXT,
        'adjusted', c.adjusted::TEXT
    ) ORDER BY (c.requested_by = a.actor) DESC)
        FROM (
        SELECT requested_by,
        COALESCE(sum(CASE WHEN kind = 'contribution' THEN amount ELSE 0 END), 0) AS contributed,
        COALESCE(sum(CASE WHEN kind = 'withdrawal' THEN -amount ELSE 0 END), 0) AS withdrawn,
        COALESCE(sum(CASE WHEN kind = 'adjustment' THEN amount ELSE 0 END), 0) AS adjusted
        FROM budget_savings.movements
        WHERE fund_id = f.id AND decision = 'confirmed' AND kind <> 'target'
        GROUP BY requested_by
    ) c
    ), '[]'),
        'movements', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', m.id, 'kind', m.kind, 'amount', m.amount::TEXT, 'reason', m.reason,
        'at', m.created_at, 'decision', m.decision, 'decidedAt', m.decided_at,
        'mine', m.requested_by = a.actor, 'canConfirm', m.approver = a.actor
        AND m.grant_id IS NOT DISTINCT FROM g.id,
        'reversesMovementId', m.reverses_movement_id,
        'expense', CASE WHEN app_internal.can_read_resource(h, m.expense_id) THEN m.expense_id END
    ) ORDER BY m.created_at DESC, m.id DESC) FROM budget_savings.movements m
        WHERE m.fund_id = f.id), '[]'),
        'history', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'commandId', e.command_id, 'action', e.action, 'at', e.recorded_at, 'mine', e.actor_id = a.actor,
        'reason', e.reason,
        'before', COALESCE(e.before_value->>'target', e.before_value->>'state'),
        'after', COALESCE(e.after_value->>'target', e.after_value->>'state')
    ) ORDER BY e.recorded_at DESC, e.command_id DESC) FROM budget_savings.history e
        WHERE e.resource_id = f.id
        AND e.action IN ('fund.create', 'fund.state', 'fund.confirm', 'fund.reject', 'fund.cancel',
        'fund.grant', 'fund.revoke', 'fund.correct_movement')), '[]')
    )
    FROM account_platform.resources r CROSS JOIN (SELECT app_internal.session_actor(h) actor) a
    LEFT JOIN account_platform.resource_grants g ON g.resource_id = r.id
        AND g.revoked_at IS NULL
    WHERE r.id = f.id AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, r.id)
$$;
