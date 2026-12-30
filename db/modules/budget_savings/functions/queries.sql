-- Budget Savings / Queries

CREATE FUNCTION app_internal.read_budget_savings(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target_space UUID;
    projection JSONB;
    legacy JSONB;
BEGIN
    IF q->>'view' = 'balances' AND NULLIF(q->>'spaceId', '') IS NOT NULL THEN
        IF actor IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        target_space := (q->>'spaceId')::UUID;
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
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'spaceId', cs.id,
            'state', cs.state,
            'processingUntil', d.processing_until,
            'balances', budget_savings.compute_balances_for_space(h, cs.id)
        ) ORDER BY cs.created_at DESC), '[]'::JSONB)
        INTO legacy
        FROM account_platform.couple_memberships am
        JOIN account_platform.couple_spaces cs ON cs.id = am.space_id
        JOIN account_platform.space_disconnects d ON d.space_id = cs.id
        WHERE am.account_id = actor
            AND cs.state IN ('disconnecting', 'frozen')
            AND d.processing_until > clock_timestamp()
            AND d.initiated_at + INTERVAL '30 days' > clock_timestamp();
        RETURN projection || jsonb_build_object('legacySpaceBalances', legacy);
    END IF;
    RETURN projection;
END;
$$;

CREATE FUNCTION app_internal.read_budget_savings_0358(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    source UUID := (q->>'source')::UUID;
    result JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF q->>'view' = 'spaces' THEN
        RETURN COALESCE((
            SELECT jsonb_agg(budget_savings.space_details(h, s) ORDER BY s.updated_at DESC, s.title)
            FROM budget_savings.spaces s JOIN account_platform.resources r ON r.id = s.id
            WHERE r.deleted_at IS NULL AND app_internal.can_read_resource(h, s.id)
        ), '[]');
    END IF;
    IF q->>'view' = 'progress' THEN
        IF NOT EXISTS (SELECT FROM account_platform.resources r WHERE r.id = source
            AND ((r.module = 'M06' AND r.kind = 'goal') OR (r.module = 'M04'
            AND r.kind = 'trip'))
            AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, r.id)) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT budget_savings.summary(f) INTO result FROM budget_savings.fund_links l
        JOIN budget_savings.funds f ON f.id = l.fund_id
        JOIN account_platform.resources r ON r.id = f.id AND r.deleted_at IS NULL
        WHERE l.source_id = source AND app_internal.can_read_resource(h, f.id);
        RETURN COALESCE(result, 'null'::JSONB);
    END IF;
    IF q->>'view' = 'choices' THEN
        RETURN (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', f.id, 'title', f.title, 'version',
            r.version) ORDER BY f.title), '[]')
            FROM budget_savings.funds f JOIN account_platform.resources r ON r.id = f.id
            WHERE r.owner_id = actor AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,
            r.id));
    END IF;
    SELECT COALESCE(jsonb_agg(budget_savings.fund_details(h, f) ORDER BY f.updated_at DESC, f.id
        DESC), '[]')
    INTO result FROM budget_savings.funds f JOIN account_platform.resources r ON r.id = f.id
    WHERE (q->>'id' IS NULL OR f.id = (q->>'id')::UUID)
        AND (q->>'spaceId' IS NULL OR f.space_id = (q->>'spaceId')::UUID)
        AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, f.id);
    IF q->>'id' IS NOT NULL AND result = '[]'::JSONB THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN result;
END
$$;

CREATE FUNCTION app_internal.read_budget_savings_0359(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    v TEXT := q->>'view';
    result JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF v = 'context' THEN
        RETURN jsonb_build_object(
            'actorId', actor,
            'partner', (
            SELECT jsonb_build_object(
            'id', pm.account_id,
            'spaceId', cs.id,
            'spaceState', cs.state,
            'name', COALESCE(NULLIF(btrim(pr.display_name), ''), 'Người đồng hành')
        )
            FROM account_platform.couple_memberships am
            JOIN account_platform.couple_spaces cs ON cs.id = am.space_id
            JOIN account_platform.couple_memberships pm ON pm.space_id = cs.id
            AND pm.account_id <> actor
            LEFT JOIN account_platform.profiles pr ON pr.user_id = pm.account_id
            WHERE am.account_id = actor
            ORDER BY (cs.state = 'active') DESC, cs.created_at DESC
            LIMIT 1
        )
        );
    ELSIF v = 'categories' THEN
        RETURN COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', c.id, 'label', c.label, 'isBuiltin', c.is_builtin, 'isArchived', c.is_archived
        ) ORDER BY c.is_builtin DESC, c.label)
            FROM budget_savings.categories c
            WHERE (c.is_builtin OR c.owner_id = actor)
        ), '[]');
    ELSIF v = 'split_preview' THEN
        RETURN budget_savings.compute_split(
            budget_savings.amount(q->'amount', q->>'currency'),
            q->>'currency',
            COALESCE(NULLIF(q->>'splitMethod', ''), 'equal'),
            q->'participants',
            NULLIF(q->>'remainderAssignee', '')::UUID
        );
    ELSIF v = 'source_options' THEN
        RETURN COALESCE((
            SELECT jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'module', r.module)
            ORDER BY r.module, r.kind, r.created_at DESC)
            FROM account_platform.resources r
            WHERE r.deleted_at IS NULL AND r.kind IN ('visit', 'place', 'trip', 'event', 'activity',
            'booking')
            AND app_internal.can_read_resource(h, r.id)
        ), '[]');
    ELSIF v = 'expenses' THEN
        SELECT COALESCE(jsonb_agg(budget_savings.expense_details(h, e)
            ORDER BY e.spent_on DESC, e.updated_at DESC, e.id DESC), '[]')
        INTO result
        FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id = e.id
        WHERE r.deleted_at IS NULL AND app_internal.can_read_resource(h, e.id)
            AND (q->>'id' IS NULL OR e.id = (q->>'id')::UUID)
            AND (q->>'spaceId' IS NULL OR e.space_id = (q->>'spaceId')::UUID)
            AND (q->>'status' IS NULL OR e.status = q->>'status')
            AND (q->>'currency' IS NULL OR e.currency = q->>'currency')
            AND (q->>'categoryId' IS NULL OR e.category_id = (q->>'categoryId')::UUID);
        IF q->>'id' IS NOT NULL AND result = '[]'::JSONB THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN result;
    END IF;
    RETURN app_internal.read_budget_savings_0358(h, q);
END
$$;

CREATE FUNCTION app_internal.read_budget_savings_0360(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    v TEXT := q->>'view';
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF v = 'balances' THEN
        RETURN budget_savings.compute_balances(h);
    ELSIF v = 'settlements' THEN
        RETURN COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', s.id, 'senderMine', s.sender_id = actor, 'receiverMine', s.receiver_id = actor,
            'senderId', s.sender_id, 'receiverId', s.receiver_id,
            'amount', round(s.amount, budget_savings.currency_scale(s.currency))::TEXT,
            'currency', s.currency, 'settledOn', s.settled_on, 'method', s.method,
            'note', s.note, 'status', s.status, 'version', s.version,
            'expenseId', CASE WHEN s.expense_id IS NOT NULL AND app_internal.can_read_resource(h, s.expense_id)
            THEN s.expense_id END,
            'reversesSettlementId', s.reverses_settlement_id,
            'correctionReason', s.correction_reason,
            'duplicateWarning', EXISTS (
            SELECT 1 FROM budget_savings.settlements o
            WHERE o.id <> s.id AND o.status <> 'cancelled' AND o.sender_id = s.sender_id
            AND o.receiver_id = s.receiver_id AND o.amount = s.amount
            AND o.currency = s.currency AND o.settled_on = s.settled_on
        ),
            'createdAt', s.created_at, 'decidedAt', s.decided_at,
            'receivedAmount', CASE WHEN s.received_amount IS NOT NULL THEN round(s.received_amount,
            budget_savings.currency_scale(COALESCE(s.received_currency, s.currency)))::TEXT END,
            'receivedCurrency', s.received_currency,
            'fxRate', s.fx_rate::TEXT, 'fxFee', s.fx_fee::TEXT, 'fxRemainder', s.fx_remainder::TEXT
        ) ORDER BY s.created_at DESC, s.id DESC)
            FROM budget_savings.settlements s
            WHERE s.sender_id = actor OR s.receiver_id = actor
        ), '[]');
    ELSIF v = 'refunds' THEN
        RETURN COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', rf.id, 'expenseId', rf.expense_id,
            'amount', round(rf.amount, budget_savings.currency_scale(rf.currency))::TEXT,
            'currency', rf.currency, 'refundedOn', rf.refunded_on, 'reason', rf.reason,
            'status', rf.status, 'refundedToMine', rf.refunded_to = actor,
            'myPendingApproval', EXISTS (SELECT 1 FROM budget_savings.obligation_approvals oa
            WHERE oa.kind = 'refund' AND oa.target_id = rf.id AND oa.account_id = actor
            AND oa.decision = 'pending')
        ) ORDER BY rf.created_at DESC)
            FROM budget_savings.expense_refunds rf
            WHERE app_internal.can_read_resource(h, rf.expense_id)
        ), '[]');
    ELSIF v = 'adjustments' THEN
        RETURN COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', adj.id, 'expenseId', adj.expense_id,
            'deltaAmount', round(adj.delta_amount, budget_savings.currency_scale(adj.currency))::TEXT,
            'currency', adj.currency, 'adjustedOn', adj.adjusted_on, 'reason', adj.reason,
            'status', adj.status,
            'before', adj.before_snapshot, 'after', adj.after_snapshot,
            'myPendingApproval', EXISTS (SELECT 1 FROM budget_savings.obligation_approvals oa
            WHERE oa.kind = 'adjustment' AND oa.target_id = adj.id
            AND oa.account_id = actor AND oa.decision = 'pending')
        ) ORDER BY adj.created_at DESC)
            FROM budget_savings.expense_adjustments adj
            WHERE app_internal.can_read_resource(h, adj.expense_id)
        ), '[]');
    END IF;
    RETURN app_internal.read_budget_savings_0359(h, q);
END
$$;

CREATE FUNCTION app_internal.read_budget_savings_0361(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    v TEXT := q->>'view';
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF v = 'settlements' THEN
        RETURN COALESCE((SELECT jsonb_agg(item || jsonb_build_object('fxSource', s.fx_source,
            'fxEffectiveDate', s.fx_effective_date) ORDER BY s.created_at DESC)
            FROM jsonb_array_elements(app_internal.read_budget_savings_0360(h, q)) item
            JOIN budget_savings.settlements s ON s.id = (item->>'id')::UUID), '[]');
    ELSIF v = 'workspace' THEN
        RETURN jsonb_build_object(
            'funds', app_internal.read_budget_savings(h, '{"view":"funds"}'),
            'spaces', app_internal.read_budget_savings(h, '{"view":"spaces"}'),
            'context', app_internal.read_budget_savings(h, '{"view":"context"}'),
            'categories', app_internal.read_budget_savings(h, '{"view":"categories"}'),
            'expenses', app_internal.read_budget_savings(h, '{"view":"expenses"}'),
            'balances', app_internal.read_budget_savings(h, '{"view":"balances"}'),
            'settlements', app_internal.read_budget_savings(h, '{"view":"settlements"}'),
            'refunds', app_internal.read_budget_savings(h, '{"view":"refunds"}'),
            'adjustments', app_internal.read_budget_savings(h, '{"view":"adjustments"}'),
            'budgets', app_internal.read_budget_savings(h, '{"view":"budgets"}'),
            'recurring', app_internal.read_budget_savings(h, '{"view":"recurring"}'),
            'fxSnapshots', app_internal.read_budget_savings(h, '{"view":"fx"}'),
            'trips', app_internal.read_budget_savings(h, '{"view":"planning_trips"}'),
            'multiSummary', budget_savings.multi_currency_summary(h, q->>'targetCurrency')
        );
    ELSIF v = 'planning_trips' THEN
        RETURN COALESCE((SELECT jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title)
            ORDER BY t.title)
            FROM travel_planner.trips t JOIN account_platform.resources tr ON tr.id = t.id
            WHERE tr.deleted_at IS NULL AND app_internal.can_read_resource(h, t.id)), '[]');
    ELSIF v = 'budgets' THEN
        RETURN COALESCE((
            SELECT jsonb_agg(budget_savings.budget_usage(h, b) ORDER BY b.period_start DESC, b.title)
            FROM budget_savings.budgets b JOIN account_platform.resources r ON r.id = b.id
            WHERE r.deleted_at IS NULL AND app_internal.can_read_resource(h, b.id)
            AND (b.trip_id IS NULL OR app_internal.can_read_resource(h, b.trip_id))
            AND (b.space_id IS NULL OR app_internal.can_read_resource(h, b.space_id))
            AND (b.category_id IS NULL OR EXISTS (SELECT FROM budget_savings.categories cat
            WHERE cat.id = b.category_id AND (cat.is_builtin OR cat.owner_id = actor)))
        ), '[]');
    ELSIF v = 'recurring' THEN
        RETURN COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', rr.id, 'version', r.version, 'owner', r.owner_id = actor, 'title', rr.title,
            'amount', round(rr.amount, budget_savings.currency_scale(rr.currency))::TEXT,
            'currency', rr.currency, 'cadence', rr.cadence, 'intervalCount', rr.interval_count,
            'shared', jsonb_array_length(rr.template->'participants') > 1, 'anchorDate', rr.anchor_date,
            'dayOfMonth', rr.day_of_month, 'timezone', rr.timezone,
            'status', rr.status,
            'candidates', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', c.id, 'periodKey', c.period_key, 'dueDate', c.due_date,
            'amount', round(c.amount, budget_savings.currency_scale(c.currency))::TEXT,
            'currency', c.currency, 'status', c.status,
            'shared', jsonb_array_length(c.template->'participants') > 1,
            'expenseStatus', (SELECT e.status FROM budget_savings.expenses e
            WHERE e.id = c.expense_id
            AND app_internal.can_read_resource(h, e.id)), 'expenseId', CASE
            WHEN app_internal.can_read_resource(h, c.expense_id) THEN c.expense_id END
        ) ORDER BY c.due_date DESC)
            FROM budget_savings.recurring_candidates c WHERE c.rule_id = rr.id
        ), '[]')
        ) ORDER BY rr.updated_at DESC)
            FROM budget_savings.recurring_rules rr JOIN account_platform.resources r ON r.id = rr.id
            WHERE r.deleted_at IS NULL AND app_internal.can_read_resource(h, rr.id)
        ), '[]');
    ELSIF v = 'fx' THEN
        RETURN COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
            'id', f.id, 'baseCurrency', f.base_currency, 'quoteCurrency', f.quote_currency,
            'rate', f.rate::TEXT, 'effectiveDate', f.effective_date,
            'sourceLabel', f.source_label, 'method', f.method, 'confirmedAt', f.confirmed_at
        ) ORDER BY f.effective_date DESC, f.confirmed_at DESC)
            FROM budget_savings.fx_snapshots f
            WHERE f.owner_id = actor OR f.confirmed_by = actor
        ), '[]');
    ELSIF v = 'multi_currency_summary' THEN
        RETURN budget_savings.multi_currency_summary(h, q->>'targetCurrency');
    END IF;
    RETURN app_internal.read_budget_savings_0360(h, q);
END
$$;

CREATE FUNCTION app_internal.read_budget_savings_0362(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    v TEXT := q->>'view';
    requested TEXT;
    original JSONB;
    rows_json JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF q->>'spaceId' IS NOT NULL AND app_internal.can_read_resource(h, (q->>'spaceId')::UUID) IS NOT
        TRUE THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF v = 'context' THEN
        rows_json := app_internal.read_budget_savings_0361(h, q);
        IF NOT budget_savings.reconciliation_open((rows_json#>>'{partner,spaceId}')::UUID,
            '-infinity'::TIMESTAMPTZ) THEN
            RETURN rows_json || jsonb_build_object('partner', NULL);
        END IF;
        RETURN rows_json;
    END IF;
    IF v = 'download' THEN
        SELECT j.scope, x.manifest INTO requested, original
        FROM account_platform.export_jobs j JOIN budget_savings.export_requests x ON x.job_id = j.id
        WHERE j.id = (q->>'id')::UUID AND j.account_id = actor AND j.status = 'completed';
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF requested = 'shared' AND NOT budget_savings.shared_export_allowed(actor) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT COALESCE(jsonb_agg(item ORDER BY item->>'kind', item->>'id'), '[]') INTO rows_json
        FROM budget_savings.export_rows(h, requested) WHERE original ? fingerprint;
        IF jsonb_array_length(rows_json) <> jsonb_array_length(original) THEN
            RAISE EXCEPTION 'forbidden: scope changed' USING ERRCODE = '42501';
        END IF;
        RETURN jsonb_build_object('schema', 'ourspace.m07.v1', 'scope', requested,
            'exportedAt', statement_timestamp(), 'items', rows_json);
    ELSIF v = 'workspace' THEN
        RETURN app_internal.read_budget_savings_0361(h, q) || jsonb_build_object(
            'trash', COALESCE((SELECT jsonb_agg(jsonb_build_object(
            'id', ti.id, 'title', ti.title_key, 'expiresAt', ti.expires_at)
            ORDER BY ti.trashed_at DESC)
            FROM account_platform.trashed_items ti WHERE ti.source_module = 'M07'
            AND ti.source_type = 'expense'
            AND ti.owner_id = actor AND ti.state = 'trashed' AND ti.expires_at > statement_timestamp
            ()), '[]'),
            'exports', COALESCE((SELECT jsonb_agg(jsonb_build_object(
            'id', j.id, 'scope', j.scope, 'createdAt', j.created_at)
            ORDER BY j.created_at DESC, j.id)
            FROM account_platform.export_jobs j JOIN budget_savings.export_requests x ON x.job_id =
            j.id
            WHERE j.account_id = actor AND j.status = 'completed'
            AND (j.scope = 'personal' OR budget_savings.shared_export_allowed(actor))), '[]'),
            'permissions', COALESCE((SELECT jsonb_agg(jsonb_build_object(
            'id', g.resource_id, 'grant', g.id, 'revision', p.revision, 'allowed', COALESCE(p.allowed,
            FALSE)) ORDER BY g.id)
            FROM account_platform.resources r JOIN account_platform.resource_grants g ON g.resource_id
            = r.id
            JOIN account_platform.couple_spaces cs ON cs.id = g.space_id
            AND cs.state = 'active'
            LEFT JOIN budget_savings.export_permissions p ON p.grant_id = g.id
            WHERE r.module = 'M07' AND r.owner_id = actor AND r.deleted_at IS NULL
            AND g.revoked_at IS NULL
            AND app_internal.can_read_resource(h, r.id)), '[]')
        );
    END IF;
    RETURN app_internal.read_budget_savings_0361(h, q);
END
$$;

CREATE FUNCTION app_internal.read_budget_savings_0363(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    projection JSONB := app_internal.read_budget_savings_0362(h, q);
BEGIN
    IF q->>'view' = 'workspace' THEN
        RETURN projection || jsonb_build_object(
            'receiptOptions', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', m.id, 'title', m.title)
            ORDER BY m.title, m.id)
            FROM media_library.media m JOIN account_platform.resources r ON r.id = m.id
            WHERE r.deleted_at IS NULL AND r.owner_id = app_internal.session_actor(h)
            AND app_internal.can_read_resource(h, m.id)), '[]'),
            'sourceOptions', app_internal.read_budget_savings_0362(h, '{"view":"source_options"}'));
    ELSIF q->>'view' IN ('refunds', 'adjustments') THEN
        RETURN COALESCE((SELECT jsonb_agg(x || jsonb_build_object(
            'moneyPartyMine', c.paid_by = app_internal.session_actor(h),
            'expenseVersion', c.version,
            'netBefore', round(c.net_before, budget_savings.currency_scale(x->>'currency'))::TEXT,
            'netAfter', round(c.net_before+COALESCE(a.delta_amount, -f.amount),
            budget_savings.currency_scale(x->>'currency'))::TEXT,
            'shares', COALESCE((SELECT jsonb_agg(jsonb_build_object(
            'mine', (d->>'accountId')::UUID = app_internal.session_actor(h),
            'amount', d->>'amount', 'decision', oa.decision) ORDER BY d->>'accountId')
            FROM jsonb_array_elements(COALESCE(a.allocations_delta, f.allocations)) d
            JOIN budget_savings.obligation_approvals oa ON oa.target_id = c.change_id
            AND oa.account_id = (d->>'accountId')::UUID), '[]')) ORDER BY pos)
            FROM jsonb_array_elements(projection) WITH ORDINALITY ROWS(x, pos)
            LEFT JOIN budget_savings.change_context c ON c.change_id = (x->>'id')::UUID
            LEFT JOIN budget_savings.expense_adjustments a ON a.id = c.change_id
            LEFT JOIN budget_savings.expense_refunds f ON f.id = c.change_id), '[]');
    END IF;
    IF q->>'view' = 'settlements' THEN
        RETURN COALESCE((SELECT jsonb_agg((x-'duplicateWarning') || jsonb_build_object(
            'duplicateWarning', EXISTS (SELECT FROM budget_savings.settlements other
            WHERE other.id <> s.id AND other.sender_id = s.sender_id
            AND other.receiver_id = s.receiver_id
            AND other.status <> 'cancelled' AND other.currency = s.currency
            AND other.amount = s.amount
            AND other.settled_on = s.settled_on AND budget_savings.settlement_visible(h, other)))
            ORDER BY s.created_at DESC, s.id)
            FROM jsonb_array_elements(projection) x JOIN budget_savings.settlements s ON s.id = (x
            ->>'id')::UUID
            WHERE budget_savings.settlement_visible(h, s)), '[]');
    END IF;
    RETURN projection;
END
$$;
