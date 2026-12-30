-- Budget Savings / Expenses

CREATE FUNCTION budget_savings.change_expense(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    target UUID := (q->>'id')::UUID;
    receipt_id UUID;
BEGIN
    IF op IN ('expense.receipt.unlink', 'expense.submit') AND target IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resources
        WHERE id = target AND module = 'M07' AND kind = 'expense' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR app_internal.can_read_resource(h, target) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF op = 'expense.submit' AND NOT q ?| ARRAY['payments', 'participants'] THEN
        -- A draft can outlive a grant. Revalidate the original parties and the
        -- original percentage/weight inputs, never the computed monetary shares.
        SELECT q || jsonb_build_object(
            'participants', e.split_config->'participants',
            'payments', COALESCE((SELECT jsonb_agg(jsonb_build_object(
            'accountId', p.payer_id, 'amount', round(p.amount, budget_savings.currency_scale(e.currency))::TEXT)
            ORDER BY p.payer_id) FROM budget_savings.expense_payments p
            WHERE p.expense_id = e.id), '[]'::JSONB)
        ) INTO STRICT q FROM budget_savings.expenses e WHERE e.id = target FOR UPDATE;
    ELSIF op = 'expense.receipt.unlink' AND target IS NOT NULL THEN
        SELECT receipt_media_id INTO receipt_id FROM budget_savings.expenses
            WHERE id = target FOR UPDATE;
        IF receipt_id IS NOT NULL AND app_internal.can_read_resource(h, receipt_id) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    END IF;
    RETURN budget_savings.change_expense_0363(h, actor, cmd, q);
END
$$;

CREATE FUNCTION budget_savings.change_expense_0359(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    op TEXT := q->>'op';
    exp_id UUID := (q->>'id')::UUID;
    r account_platform.resources;
    e budget_savings.expenses;
    g account_platform.resource_grants;
    prior JSONB;
    amt NUMERIC;
    curr TEXT;
    ttl TEXT;
    dt DATE;
    space_ref UUID := NULLIF(q->>'spaceId', '')::UUID;
    cat_ref UUID := NULLIF(q->>'categoryId', '')::UUID;
    split_m TEXT := COALESCE(NULLIF(q->>'splitMethod', ''), 'equal');
    rem_assignee UUID := NULLIF(q->>'remainderAssignee', '')::UUID;
    is_draft BOOLEAN := COALESCE((q->>'draft')::BOOLEAN, FALSE);
    party_res JSONB;
    other_count INTEGER := 0;
    new_status TEXT;
    opt record;
    src_id UUID := NULLIF(q->>'sourceId', '')::UUID;
    src_kind TEXT;
    media_id UUID := NULLIF(q->>'mediaId', '')::UUID;
    ap budget_savings.expense_approvals;
    pending_others INTEGER;
    p_reason TEXT := btrim(COALESCE(q->>'reason', ''));
    new_ver BIGINT;
    has_partner_space BOOLEAN := FALSE;
BEGIN
    IF op = 'expense.create' THEN
        ttl := btrim(COALESCE(q->>'title', ''));
        IF NOT is_draft AND ttl = '' THEN
            RAISE EXCEPTION 'title required' USING ERRCODE = '22023';
        END IF;
        IF ttl = '' THEN
            ttl := 'Khoản nháp';
        END IF;
        curr := q->>'currency';
        IF curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN
            RAISE EXCEPTION 'invalid currency' USING ERRCODE = '22023';
        END IF;
        amt := budget_savings.amount(q->'amount', curr);
        IF amt <= 0 THEN
            RAISE EXCEPTION 'invalid amount' USING ERRCODE = '22023';
        END IF;
        dt := (q->>'spentOn')::DATE;
        IF dt IS NULL OR NOT isfinite(dt) THEN
            RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
        END IF;
        IF space_ref IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM budget_savings.spaces sp JOIN account_platform.resources sr ON sr.id = sp.id
            WHERE sp.id = space_ref AND sr.deleted_at IS NULL AND sp.state = 'active'
            AND sr.owner_id = actor
        ) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF cat_ref IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM budget_savings.categories c WHERE c.id = cat_ref
            AND (c.is_builtin OR c.owner_id = actor) AND NOT c.is_archived
        ) THEN
            RAISE EXCEPTION 'invalid category' USING ERRCODE = '22023';
        END IF;
        exp_id := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (exp_id, 'M07', 'expense', actor);
        INSERT INTO budget_savings.expenses(
            id, space_id, category_id, title, amount, currency, spent_on, payer_id, status, notes,
            split_method, split_config
        ) VALUES (
            exp_id, space_ref, cat_ref, ttl, amt, curr, dt, actor, 'draft', COALESCE(q->>'notes', ''),
            split_m, '{}'::JSONB
        );
        party_res := budget_savings.sync_expense_parties(
            exp_id, actor, amt, curr, q->'payments', split_m, q->'participants', rem_assignee,
            is_draft
        );
        other_count := (party_res->>'otherCount')::INTEGER;
        IF is_draft THEN
            new_status := 'draft';
        ELSIF other_count > 0 THEN
            -- DEC-03.A1: Block creating new shared obligation when couple space is not active.
            IF EXISTS (
                SELECT 1 FROM account_platform.couple_memberships cm
                JOIN account_platform.couple_spaces cs ON cs.id = cm.space_id
                WHERE cm.account_id = actor AND cs.state <> 'active'
            ) AND NOT EXISTS (
                SELECT 1 FROM account_platform.couple_memberships cm
                JOIN account_platform.couple_spaces cs ON cs.id = cm.space_id
                WHERE cm.account_id = actor AND cs.state = 'active'
            ) THEN
                RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
            END IF;
            new_status := 'pending';
        ELSE
            new_status := 'confirmed';
        END IF;
        UPDATE budget_savings.expenses SET
        status = new_status,
            split_config = COALESCE(party_res->'split', '{}'::JSONB) || jsonb_build_object(
            'participants', COALESCE(q->'participants', '[]'::JSONB),
            'remainderAssignee', rem_assignee
        ),
            confirmed_at = CASE WHEN new_status = 'confirmed' THEN clock_timestamp()
            ELSE NULL END
        WHERE id = exp_id;
        IF NOT is_draft THEN
            INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version,
                decision, decided_at)
            SELECT exp_id, al.account_id, 1,
                CASE WHEN al.account_id = actor THEN 'approved' ELSE 'pending' END,
                CASE WHEN al.account_id = actor THEN clock_timestamp()
                ELSE NULL END
            FROM budget_savings.expense_allocations al WHERE al.expense_id = exp_id
            ON CONFLICT DO NOTHING;
        END IF;
        INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
            before_value, after_value)
        VALUES (cmd, exp_id, actor, op, COALESCE(NULLIF(p_reason, ''), op), NULL,
            jsonb_build_object('title', ttl, 'amount', amt::TEXT, 'currency', curr, 'status',
            new_status, 'version', 1));
        RETURN exp_id;
    END IF;

    SELECT * INTO r FROM account_platform.resources WHERE id = exp_id
        AND module = 'M07'
        AND kind = 'expense' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h, exp_id) IS NOT TRUE THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id = exp_id FOR UPDATE;
    SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id = exp_id
        AND revoked_at IS NULL FOR SHARE;
    IF r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
        RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
    END IF;
    prior := jsonb_build_object('title', e.title, 'amount', e.amount::TEXT, 'currency', e.currency,
        'status', e.status, 'splitMethod', e.split_method, 'version', r.version);

    IF op IN ('expense.approve', 'expense.reject') THEN
        -- D08 / AC-M07-75: Only the beneficiary themselves may approve/reject their obligation.
        SELECT * INTO ap FROM budget_savings.expense_approvals
        WHERE expense_id = exp_id AND beneficiary_id = actor AND expense_version = r.version
            AND decision = 'pending'
        FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF g.id IS NOT NULL AND actor <> r.owner_id THEN
            PERFORM 1 FROM account_platform.couple_spaces WHERE id = g.space_id
                AND state = 'active' FOR SHARE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
            END IF;
        END IF;
        IF op = 'expense.reject' THEN
            UPDATE budget_savings.expense_approvals SET decision = 'rejected', reason = p_reason,
                decided_at = clock_timestamp()
            WHERE id = ap.id;
            UPDATE budget_savings.expenses SET status = 'rejected', updated_at = clock_timestamp()
                WHERE id = exp_id;
        ELSE
            UPDATE budget_savings.expense_approvals SET decision = 'approved', reason = p_reason,
                decided_at = clock_timestamp()
            WHERE id = ap.id;
            SELECT count(*) INTO pending_others FROM budget_savings.expense_approvals
            WHERE expense_id = exp_id AND expense_version = r.version
                AND decision <> 'approved';
            IF pending_others = 0 THEN
                UPDATE budget_savings.expenses SET status = 'confirmed', confirmed_at =
                    clock_timestamp(), updated_at = clock_timestamp()
                WHERE id = exp_id;
            END IF;
        END IF;
        UPDATE account_platform.resources SET version = version+1 WHERE id = exp_id
            RETURNING version INTO new_ver;
        -- Carry forward approvals only when moving to final confirmed/rejected? No: version bump marks decision.
        INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version,
            decision, reason, decided_at, grant_id)
        SELECT expense_id, beneficiary_id, new_ver, decision, reason, decided_at, grant_id
        FROM budget_savings.expense_approvals WHERE expense_id = exp_id
            AND expense_version = r.version;
        INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
            before_value, after_value)
        VALUES (cmd, exp_id, actor, op, COALESCE(NULLIF(p_reason, ''), op), prior,
            jsonb_build_object('status', (SELECT status FROM budget_savings.expenses
            WHERE id = exp_id), 'version', new_ver));
        RETURN exp_id;
    END IF;

    IF actor <> r.owner_id AND (g.grantee_id IS DISTINCT FROM actor
        OR g.role IS DISTINCT FROM 'editor'
        OR op NOT IN ('expense.edit', 'expense.source.link', 'expense.source.unlink',
        'expense.receipt.link', 'expense.receipt.unlink')) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF g.id IS NOT NULL AND op <> 'expense.revoke' THEN
        PERFORM 1 FROM account_platform.couple_spaces WHERE id = g.space_id
            AND state = 'active' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF op = 'expense.grant' THEN
        IF g.id IS NOT NULL THEN
            RAISE EXCEPTION 'already shared' USING ERRCODE = '40001';
        END IF;
        SELECT * INTO opt FROM app_internal.resource_sharing_options(h, exp_id)
        WHERE role = q->>'role' AND space_id = (q->>'space')::UUID
            AND recipient_id = (q->>'recipient')::UUID;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), exp_id, opt.space_id, opt.recipient_id,
            opt.role, r.version, TRUE);
        UPDATE budget_savings.expense_approvals SET grant_id = (
            SELECT id FROM account_platform.resource_grants WHERE resource_id = exp_id
            AND revoked_at IS NULL LIMIT 1
        ) WHERE expense_id = exp_id AND expense_version = r.version
            AND beneficiary_id = opt.recipient_id;
        new_ver := r.version + 1;
        INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version,
            decision, reason, decided_at, grant_id)
        SELECT expense_id, beneficiary_id, new_ver, decision, reason, decided_at, grant_id
        FROM budget_savings.expense_approvals WHERE expense_id = exp_id
            AND expense_version = r.version
        ON CONFLICT DO NOTHING;
    ELSIF op = 'expense.revoke' THEN
        IF g.id IS NULL OR g.id IS DISTINCT FROM (q->>'grant')::UUID THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), exp_id, g.id, r.version,
            TRUE);
        new_ver := r.version + 1;
    ELSIF op IN ('expense.edit', 'expense.submit') THEN
        IF e.status = 'void' THEN
            RAISE EXCEPTION 'expense voided' USING ERRCODE = '22023';
        END IF;
        ttl := btrim(COALESCE(q->>'title', e.title));
        IF ttl = '' THEN
            RAISE EXCEPTION 'title required' USING ERRCODE = '22023';
        END IF;
        curr := COALESCE(NULLIF(q->>'currency', ''), e.currency);
        amt := CASE WHEN q ? 'amount' THEN budget_savings.amount(q->'amount', curr)
            ELSE e.amount END;
        IF amt <= 0 THEN
            RAISE EXCEPTION 'invalid amount' USING ERRCODE = '22023';
        END IF;
        dt := COALESCE((q->>'spentOn')::DATE, e.spent_on);
        cat_ref := CASE WHEN q ? 'categoryId' THEN NULLIF(q->>'categoryId', '')::UUID
            ELSE e.category_id END;
        split_m := COALESCE(NULLIF(q->>'splitMethod', ''), e.split_method);
        is_draft := CASE WHEN op = 'expense.submit' THEN FALSE ELSE COALESCE((q->>'draft')::BOOLEAN,
            e.status = 'draft') END;
        IF cat_ref IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM budget_savings.categories c WHERE c.id = cat_ref
            AND (c.is_builtin OR c.owner_id = r.owner_id) AND NOT c.is_archived
        ) THEN
            RAISE EXCEPTION 'invalid category' USING ERRCODE = '22023';
        END IF;
        UPDATE budget_savings.expenses SET
        title = ttl, amount = amt, currency = curr, spent_on = dt, category_id = cat_ref,
            notes = COALESCE(q->>'notes', e.notes), split_method = split_m, updated_at =
            clock_timestamp()
        WHERE id = exp_id;
        IF q ? 'payments' OR q ? 'participants' OR op = 'expense.submit' THEN
            party_res := budget_savings.sync_expense_parties(
                exp_id, r.owner_id, amt, curr,
                CASE WHEN q ? 'payments' THEN q->'payments' ELSE (
                SELECT COALESCE(jsonb_agg(jsonb_build_object('accountId', p.payer_id, 'amount', p.amount::TEXT)),
                '[]'::JSONB)
                FROM budget_savings.expense_payments p WHERE p.expense_id = exp_id) END,
                split_m,
                CASE WHEN q ? 'participants' THEN q->'participants'
                ELSE (
                SELECT COALESCE(jsonb_agg(jsonb_build_object('accountId', al.account_id, 'value', al.amount::TEXT)),
                '[]'::JSONB)
                FROM budget_savings.expense_allocations al WHERE al.expense_id = exp_id) END,
                CASE WHEN q ? 'remainderAssignee' THEN rem_assignee
                ELSE NULLIF(e.split_config->>'remainderAssignee', '')::UUID END,
                is_draft
            );
            other_count := (party_res->>'otherCount')::INTEGER;
            UPDATE budget_savings.expenses SET split_config = COALESCE(party_res->'split', '{}'::JSONB)
                || jsonb_build_object(
                'participants', CASE WHEN q ? 'participants' THEN q->'participants'
                ELSE COALESCE(e.split_config->'participants', '[]'::JSONB) END,
                'remainderAssignee', CASE WHEN q ? 'remainderAssignee' THEN rem_assignee
                ELSE NULLIF(e.split_config->>'remainderAssignee', '')::UUID END
            ) WHERE id = exp_id;
        ELSE
            SELECT count(*) INTO other_count FROM budget_savings.expense_allocations
            WHERE expense_id = exp_id AND account_id <> r.owner_id;
        END IF;
        UPDATE account_platform.resources SET version = version+1 WHERE id = exp_id
            RETURNING version INTO new_ver;
        IF is_draft THEN
            new_status := 'draft';
        ELSIF other_count > 0 THEN
            -- Any financial edit invalidates old partner approvals for the new version (BR-M07-76, AC-M07-13).
            new_status := 'pending';
            INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version,
                decision, decided_at, grant_id)
            SELECT exp_id, al.account_id, new_ver,
                CASE WHEN al.account_id = actor THEN 'approved' ELSE 'pending' END,
                CASE WHEN al.account_id = actor THEN clock_timestamp()
                ELSE NULL END,
                CASE WHEN al.account_id = g.grantee_id THEN g.id ELSE NULL END
            FROM budget_savings.expense_allocations al WHERE al.expense_id = exp_id;
        ELSE
            new_status := 'confirmed';
        END IF;
        UPDATE budget_savings.expenses SET status = new_status,
            confirmed_at = CASE WHEN new_status = 'confirmed' THEN clock_timestamp()
            ELSE confirmed_at END
        WHERE id = exp_id;
    ELSIF op = 'expense.receipt.link' THEN
        IF media_id IS NULL OR NOT EXISTS (
            SELECT 1 FROM media_library.media m JOIN account_platform.resources mr ON mr.id = m.id
            WHERE m.id = media_id AND mr.module = 'M02' AND mr.deleted_at IS NULL
            AND app_internal.can_read_resource(h, media_id)
        ) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE budget_savings.expenses SET receipt_media_id = media_id, updated_at = clock_timestamp
            () WHERE id = exp_id;
        INSERT INTO media_library.media_usage_links(
            id, media_id, consumer_module, consumer_resource_id, placement_id, usage_type,
            created_by
        ) VALUES (gen_random_uuid(), media_id, 'M07', exp_id, exp_id, 'receipt', actor)
        ON CONFLICT DO NOTHING;
        UPDATE account_platform.resources SET version = version+1 WHERE id = exp_id
            RETURNING version INTO new_ver;
    ELSIF op = 'expense.receipt.unlink' THEN
        UPDATE media_library.media_usage_links SET revoked_at = clock_timestamp(), revoked_by =
            actor
        WHERE consumer_module = 'M07' AND consumer_resource_id = exp_id
            AND usage_type = 'receipt' AND revoked_at IS NULL;
        UPDATE budget_savings.expenses SET receipt_media_id = NULL, updated_at = clock_timestamp()
            WHERE id = exp_id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = exp_id
            RETURNING version INTO new_ver;
    ELSIF op = 'expense.source.link' THEN
        SELECT sr.kind INTO src_kind FROM account_platform.resources sr
        WHERE sr.id = src_id AND sr.deleted_at IS NULL AND app_internal.can_read_resource(h, src_id)
            AND sr.kind IN ('visit', 'place', 'trip', 'event', 'activity', 'booking');
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        INSERT INTO budget_savings.expense_sources(expense_id, source_id, source_kind, linked_by)
        VALUES (exp_id, src_id, src_kind, actor) ON CONFLICT DO NOTHING;
        UPDATE account_platform.resources SET version = version+1 WHERE id = exp_id
            RETURNING version INTO new_ver;
    ELSIF op = 'expense.source.unlink' THEN
        DELETE FROM budget_savings.expense_sources WHERE expense_id = exp_id
            AND source_id = src_id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = exp_id
            RETURNING version INTO new_ver;
    ELSE
        RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
    END IF;

    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
        before_value, after_value)
    VALUES (cmd, exp_id, actor, op, COALESCE(NULLIF(p_reason, ''), op), prior,
        jsonb_build_object('status', (SELECT status FROM budget_savings.expenses
        WHERE id = exp_id),
        'amount', (SELECT amount::TEXT FROM budget_savings.expenses
        WHERE id = exp_id),
        'version', COALESCE(new_ver, r.version+1)));
    RETURN exp_id;
END
$_$;

CREATE FUNCTION budget_savings.change_expense_0363(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    target UUID := (q->>'id')::UUID;
    r account_platform.resources;
    e budget_savings.expenses;
    g account_platform.resource_grants;
    party UUID;
    v BIGINT;
    owner_account UUID := actor;
    current_status TEXT;
BEGIN
    IF op <> 'expense.create' THEN
        SELECT * INTO r FROM account_platform.resources
        WHERE id = target AND module = 'M07' AND kind = 'expense' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR app_internal.can_read_resource(h, target) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
        SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id = target FOR UPDATE;
        SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id = target
            AND revoked_at IS NULL FOR SHARE;
        owner_account := r.owner_id;
        IF op IN ('expense.approve', 'expense.reject') THEN
            IF e.status <> 'pending' OR g.id IS NULL OR NOT EXISTS (
                SELECT FROM budget_savings.expense_approvals ap
                WHERE ap.expense_id = target AND ap.expense_version = r.version
                AND ap.beneficiary_id = actor
                AND ap.decision = 'pending' AND (actor = owner_account
                OR ap.grant_id = g.id)
            ) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            PERFORM 1 FROM account_platform.couple_spaces WHERE id = g.space_id
                AND state = 'active' FOR SHARE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
            END IF;
        ELSIF op IN ('expense.edit', 'expense.submit') THEN
            IF (op = 'expense.submit' AND e.status <> 'draft')
                OR EXISTS (SELECT FROM budget_savings.settlements WHERE expense_id = target)
                OR EXISTS (SELECT FROM budget_savings.expense_refunds
                WHERE expense_id = target)
                OR EXISTS (SELECT FROM budget_savings.expense_adjustments
                WHERE expense_id = target)
                OR (e.status = 'confirmed' AND (actor <> owner_account
                OR COALESCE((q->>'draft')::BOOLEAN, FALSE))) THEN
                RAISE EXCEPTION 'conflict: adjustment required' USING ERRCODE = '40001';
            END IF;
            IF (q ?| ARRAY['amount', 'currency', 'payments', 'participants', 'splitMethod',
                'remainderAssignee']
                OR (e.status = 'draft' AND q->'draft' = 'false'::JSONB))
                AND (jsonb_typeof(q->'payments') IS DISTINCT FROM 'array'
                OR jsonb_typeof(q->'participants') IS DISTINCT FROM 'array') THEN
                RAISE EXCEPTION 'invalid expense breakdown' USING ERRCODE = '22023';
            END IF;
            INSERT INTO budget_savings.expense_revisions(expense_id, version, actor_id, command_id,
                original)
            VALUES (target, r.version, actor, cmd, jsonb_build_object('expense', to_jsonb(e),
                'payments', (SELECT jsonb_agg(to_jsonb(p)) FROM budget_savings.expense_payments p
                WHERE p.expense_id = target),
                'allocations', (SELECT jsonb_agg(to_jsonb(a)) FROM budget_savings.expense_allocations
                a WHERE a.expense_id = target)));
        ELSIF op = 'expense.source.unlink' AND app_internal.can_read_resource(h, (q->>'sourceId')::UUID)
            IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        ELSIF op = 'expense.receipt.link' AND e.receipt_media_id IS NOT NULL THEN
            RAISE EXCEPTION 'conflict: remove previous receipt' USING ERRCODE = '40001';
        END IF;
    END IF;

    IF op IN ('expense.create', 'expense.edit', 'expense.submit') THEN
        FOR party IN SELECT DISTINCT (x->>'accountId')::UUID
        FROM jsonb_array_elements(COALESCE(q->'participants', '[]') || COALESCE(q->'payments', '[]'))
            x
        LOOP
            IF party IS DISTINCT FROM owner_account THEN
                PERFORM 1 FROM account_platform.couple_spaces cs
                JOIN account_platform.couple_memberships a ON a.space_id = cs.id
                    AND a.account_id = owner_account
                JOIN account_platform.couple_memberships b ON b.space_id = cs.id
                    AND b.account_id = party
                WHERE cs.state = 'active' AND (g.id IS NULL OR g.space_id = cs.id) FOR SHARE OF cs;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
                END IF;
            END IF;
        END LOOP;
    END IF;
    target := budget_savings.change_expense_0359(h, actor, cmd, q);
    SELECT version INTO v FROM account_platform.resources WHERE id = target;
    IF op IN ('expense.create', 'expense.edit', 'expense.submit') THEN
        SELECT status INTO current_status FROM budget_savings.expenses
            WHERE id = target;
        IF current_status <> 'draft' THEN
            -- A payer may have no beneficiary allocation. Their payment still needs
            -- their own acknowledgement. An editor cannot approve for the owner.
            INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version,
                decision, decided_at, grant_id)
            SELECT target, p.id, v, CASE WHEN p.id = actor THEN 'approved'
                ELSE 'pending' END,
                CASE WHEN p.id = actor THEN clock_timestamp() END, CASE
                WHEN p.id = g.grantee_id THEN g.id END
            FROM (SELECT payer_id id FROM budget_savings.expense_payments
                WHERE expense_id = target
                UNION SELECT account_id FROM budget_savings.expense_allocations
                WHERE expense_id = target
                UNION SELECT owner_account) p
            ON CONFLICT(expense_id, beneficiary_id, expense_version) DO NOTHING;
            IF EXISTS (SELECT FROM budget_savings.expense_approvals
                WHERE expense_id = target
                AND expense_version = v AND decision = 'pending') THEN
                UPDATE budget_savings.expenses SET status = 'pending', confirmed_at = NULL
                    WHERE id = target;
                UPDATE budget_savings.history SET after_value = after_value ||
                    '{"status":"pending"}'
                WHERE command_id = cmd AND actor_id = actor;
            END IF;
        END IF;
    ELSIF op IN ('expense.source.link', 'expense.source.unlink', 'expense.receipt.link',
        'expense.receipt.unlink', 'expense.revoke') THEN
        INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version,
            decision, reason, decided_at, grant_id)
        SELECT target, beneficiary_id, v, decision, reason, decided_at, CASE
            WHEN op <> 'expense.revoke' THEN grant_id END
        FROM budget_savings.expense_approvals WHERE expense_id = target
            AND expense_version = r.version;
    END IF;
    RETURN target;
END
$$;

CREATE FUNCTION budget_savings.change_refund_or_adjust(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    target UUID := (q->>'id')::UUID;
    parent UUID;
    r account_platform.resources;
    e budget_savings.expenses;
    g account_platform.resource_grants;
    context_row budget_savings.change_context;
    net NUMERIC;
    changes JSONB;
    required_accounts UUID[];
    paid UUID;
    amount_change NUMERIC;
    updated_net NUMERIC;
    audit_after JSONB;
BEGIN
    IF op = 'expense.void' THEN
        parent := target;
    ELSIF op IN ('refund.create', 'adjustment.create') THEN
        parent := (q->>'expenseId')::UUID;
    ELSE
        SELECT * INTO context_row FROM budget_savings.change_context
            WHERE change_id = target;
        parent := context_row.expense_id;
    END IF;
    SELECT * INTO r FROM account_platform.resources WHERE id = parent
        AND module = 'M07'
        AND kind = 'expense' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h, parent) IS NOT TRUE THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id = parent FOR UPDATE;
    SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id = parent
        AND revoked_at IS NULL FOR SHARE;
    IF g.id IS NOT NULL THEN
        PERFORM 1 FROM account_platform.couple_spaces WHERE id = g.space_id
            AND state = 'active' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF q ? 'version' AND (q->>'version')::BIGINT IS DISTINCT FROM r.version THEN
        RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
    END IF;
    SELECT array_agg(id) INTO required_accounts FROM (
        SELECT payer_id id FROM budget_savings.expense_payments WHERE expense_id = parent
        UNION SELECT account_id FROM budget_savings.expense_allocations
        WHERE expense_id = parent
        UNION SELECT r.owner_id
    ) p;
    IF op = 'expense.void' THEN
        IF EXISTS (SELECT FROM budget_savings.settlements WHERE expense_id = parent)
            OR EXISTS (SELECT FROM budget_savings.expense_refunds WHERE expense_id = parent)
            OR EXISTS (SELECT FROM budget_savings.expense_adjustments
            WHERE expense_id = parent)
            OR (e.status = 'confirmed' AND cardinality(required_accounts) > 1) THEN
            RAISE EXCEPTION 'settled debt cannot be voided' USING ERRCODE = '40001';
        END IF;
        IF NULLIF(btrim(q->>'reason'), '') IS NULL THEN
            RAISE EXCEPTION 'invalid reason' USING ERRCODE = '22023';
        END IF;
        RETURN budget_savings.change_refund_or_adjust_0360(h, actor, cmd, q);
    END IF;
    IF e.status <> 'confirmed' OR (cardinality(required_accounts) > 1
        AND
        (g.id IS NULL OR NOT g.grantee_id = ANY(required_accounts))) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    net := budget_savings.expense_net_amount(parent);
    IF op IN ('refund.create', 'adjustment.create') THEN
        IF actor <> r.owner_id AND NOT COALESCE(g.role = 'editor' AND g.grantee_id = actor, FALSE)
            THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF op = 'refund.create' THEN
            changes := q->'allocations';
            paid := COALESCE((q->>'refundedTo')::UUID, actor);
        ELSE
            changes := q->'allocationsDelta';
            paid := (q->>'paidBy')::UUID;
        END IF;
        IF paid IS NULL OR NOT paid = ANY(required_accounts) OR NOT isfinite(COALESCE((q->>'date')::DATE,
            CURRENT_DATE))
            OR jsonb_typeof(changes) IS DISTINCT FROM 'array' THEN
            RAISE EXCEPTION 'invalid change details' USING ERRCODE = '22023';
        END IF;
        IF EXISTS (SELECT FROM jsonb_array_elements(changes) x WHERE (x->>'accountId') IS NULL
            OR NOT (x->>'accountId')::UUID = ANY(required_accounts)
            OR (op = 'refund.create' AND budget_savings.amount(x->'amount', e.currency) < 0))
            OR (SELECT count(DISTINCT (x->>'accountId')::UUID) FROM jsonb_array_elements(changes) x)
            <> jsonb_array_length(changes) THEN
            RAISE EXCEPTION 'invalid allocation' USING ERRCODE = '22023';
        END IF;
        -- Include a zero share for an omitted affected party. Their approval
        -- remains necessary even if they only paid for somebody else.
        changes := changes || COALESCE((SELECT jsonb_agg(jsonb_build_object('accountId', u, 'amount',
            '0'))
            FROM unnest(required_accounts) u WHERE NOT EXISTS (
            SELECT FROM jsonb_array_elements(changes) x WHERE (x->>'accountId')::UUID = u)), '[]');
        q := q || jsonb_build_object(CASE WHEN op = 'refund.create' THEN 'allocations'
            ELSE 'allocationsDelta' END, changes);
    ELSE
        IF context_row.grant_id IS DISTINCT FROM g.id OR context_row.version <> r.version
            OR context_row.net_before <> net THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
        IF op = 'refund.approve' THEN
            SELECT -amount INTO amount_change FROM budget_savings.expense_refunds
                WHERE id = target;
        ELSIF op = 'adjustment.approve' THEN
            SELECT delta_amount INTO amount_change FROM budget_savings.expense_adjustments
                WHERE id = target;
        END IF;
        IF net+amount_change < 0 THEN
            RAISE EXCEPTION 'invalid net amount' USING ERRCODE = '22023';
        END IF;
    END IF;
    target := budget_savings.change_refund_or_adjust_0360(h, actor, cmd, q);
    IF op IN ('refund.create', 'adjustment.create') THEN
        INSERT INTO budget_savings.change_context(change_id, expense_id, version, grant_id,
            net_before, paid_by)
        VALUES (target, parent, r.version, g.id, net, paid);
    END IF;
    updated_net := budget_savings.expense_net_amount(parent);
    IF updated_net < 0 THEN
        RAISE EXCEPTION 'invalid net amount' USING ERRCODE = '22023';
    END IF;
    audit_after := jsonb_build_object('changeId', target, 'netAmount', updated_net::TEXT,
        'version', r.version, 'decisions', (SELECT jsonb_agg(jsonb_build_object(
        'owner', a.account_id = r.owner_id, 'decision', a.decision, 'at', a.decided_at)
        ORDER BY a.account_id)
        FROM budget_savings.obligation_approvals a WHERE a.target_id = target));
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
        before_value, after_value)
    VALUES (cmd, parent, actor, op, COALESCE(NULLIF(btrim(q->>'reason'), ''), op),
        jsonb_build_object('netAmount', net::TEXT, 'version', r.version), audit_after)
    ON CONFLICT(actor_id, command_id) DO UPDATE SET
    before_value = budget_savings.history.before_value || excluded.before_value,
        after_value = budget_savings.history.after_value || excluded.after_value;
    RETURN target;
END
$$;

CREATE FUNCTION budget_savings.change_refund_or_adjust_0360(
    h TEXT,
    actor UUID,
    cmd UUID,
    q JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    exp_id UUID := (q->>'expenseId')::UUID;
    p_target_id UUID := (q->>'id')::UUID;
    e budget_savings.expenses;
    r account_platform.resources;
    amt NUMERIC;
    net_amt NUMERIC;
    sum_alloc NUMERIC := 0;
    item JSONB;
    allocs JSONB;
    refunded_to UUID;
    p_reason TEXT := btrim(COALESCE(q->>'reason', ''));
    dt DATE := COALESCE((q->>'date')::DATE, CURRENT_DATE);
    other_pending INTEGER;
    rf budget_savings.expense_refunds;
    adj budget_savings.expense_adjustments;
    has_settled BOOLEAN;
    sp_id UUID;
BEGIN
    IF op = 'expense.void' THEN
        exp_id := (q->>'id')::UUID;
        SELECT * INTO r FROM account_platform.resources WHERE id = exp_id
            AND module = 'M07' AND kind = 'expense' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR r.owner_id <> actor THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
        SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id = exp_id FOR UPDATE;
        -- AC-M07-78: Cannot void/erase an expense with confirmed settlements!
        SELECT EXISTS (SELECT 1 FROM budget_savings.settlements WHERE expense_id = exp_id
            AND status = 'confirmed') INTO has_settled;
        IF has_settled THEN
            RAISE EXCEPTION 'settled debt cannot be voided' USING ERRCODE = '40001';
        END IF;
        UPDATE budget_savings.expenses SET status = 'void', updated_at = clock_timestamp()
            WHERE id = exp_id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = exp_id;
        INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
            before_value, after_value)
        VALUES (cmd, exp_id, actor, op, COALESCE(NULLIF(p_reason, ''), op),
            jsonb_build_object('status', e.status, 'amount', e.amount::TEXT),
            jsonb_build_object('status', 'void', 'version', r.version+1));
        RETURN exp_id;
    END IF;

    IF op = 'refund.create' THEN
        SELECT * INTO r FROM account_platform.resources WHERE id = exp_id
            AND module = 'M07' AND kind = 'expense' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR app_internal.can_read_resource(h, exp_id) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id = exp_id FOR UPDATE;
        IF e.status <> 'confirmed' THEN
            RAISE EXCEPTION 'expense not confirmed' USING ERRCODE = '22023';
        END IF;
        IF p_reason = '' THEN
            RAISE EXCEPTION 'reason required' USING ERRCODE = '22023';
        END IF;
        amt := budget_savings.amount(q->'amount', e.currency);
        net_amt := budget_savings.expense_net_amount(exp_id);
        IF amt <= 0 OR amt > net_amt THEN
            RAISE EXCEPTION 'refund exceeds refundable amount' USING ERRCODE = '22023';
        END IF;
        refunded_to := COALESCE((q->>'refundedTo')::UUID, actor);
        allocs := q->'allocations';
        IF jsonb_typeof(allocs) IS DISTINCT FROM 'array' OR jsonb_array_length(allocs) = 0 THEN
            RAISE EXCEPTION 'refund allocations required' USING ERRCODE = '22023';
        END IF;
        FOR item IN SELECT * FROM jsonb_array_elements(allocs) LOOP
            sum_alloc := sum_alloc + budget_savings.amount(item->'amount', e.currency);
        END LOOP;
        IF sum_alloc <> amt THEN
            RAISE EXCEPTION 'refund allocation mismatch' USING ERRCODE = '22023';
        END IF;

        p_target_id := gen_random_uuid();
        INSERT INTO budget_savings.expense_refunds(
            id, expense_id, requested_by, refunded_to, amount, currency, refunded_on, reason,
            allocations, status, expense_version
        ) VALUES (p_target_id, exp_id, actor, refunded_to, amt, e.currency, dt, p_reason, allocs,
            'pending', r.version);
        INSERT INTO budget_savings.obligation_approvals(kind, target_id, account_id, decision,
            decided_at)
        SELECT 'refund', p_target_id, (d->>'accountId')::UUID,
            CASE WHEN (d->>'accountId')::UUID = actor THEN 'approved'
            ELSE 'pending' END,
            CASE WHEN (d->>'accountId')::UUID = actor THEN clock_timestamp()
            ELSE NULL END
        FROM jsonb_array_elements(allocs) d;
        SELECT count(*) INTO other_pending FROM budget_savings.obligation_approvals oa
        WHERE oa.kind = 'refund' AND oa.target_id = p_target_id AND oa.decision <> 'approved';
        IF other_pending = 0 THEN
            UPDATE budget_savings.expense_refunds SET status = 'confirmed', decided_at =
                clock_timestamp() WHERE id = p_target_id;
        END IF;
        INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
            before_value, after_value)
        VALUES (cmd, exp_id, actor, op, p_reason,
            jsonb_build_object('netAmount', net_amt::TEXT),
            jsonb_build_object('refundId', p_target_id, 'refundAmount', amt::TEXT, 'refundedOn', dt,
            'status', CASE WHEN other_pending = 0 THEN 'confirmed'
            ELSE 'pending' END));
        RETURN p_target_id;
    END IF;

    IF op IN ('refund.approve', 'refund.reject') THEN
        SELECT * INTO rf FROM budget_savings.expense_refunds WHERE id = p_target_id
            AND status = 'pending' FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE budget_savings.obligation_approvals oa SET
        decision = CASE WHEN op = 'refund.approve' THEN 'approved'
            ELSE 'rejected' END,
            reason = p_reason, decided_at = clock_timestamp()
        WHERE oa.kind = 'refund' AND oa.target_id = p_target_id AND oa.account_id = actor
            AND oa.decision = 'pending';
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF op = 'refund.reject' THEN
            UPDATE budget_savings.expense_refunds SET status = 'rejected', decided_at =
                clock_timestamp() WHERE id = p_target_id;
        ELSE
            SELECT count(*) INTO other_pending FROM budget_savings.obligation_approvals oa
            WHERE oa.kind = 'refund' AND oa.target_id = p_target_id
                AND oa.decision <> 'approved';
            IF other_pending = 0 THEN
                UPDATE budget_savings.expense_refunds SET status = 'confirmed', decided_at =
                    clock_timestamp() WHERE id = p_target_id;
            END IF;
        END IF;
        INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
            before_value, after_value)
        VALUES (cmd, rf.expense_id, actor, op, COALESCE(NULLIF(p_reason, ''), op),
            jsonb_build_object('refundId', p_target_id, 'status', 'pending'),
            jsonb_build_object('refundId', p_target_id, 'status', (SELECT status
            FROM budget_savings.expense_refunds WHERE id = p_target_id)));
        RETURN p_target_id;
    END IF;

    IF op = 'adjustment.create' THEN
        SELECT * INTO r FROM account_platform.resources WHERE id = exp_id
            AND module = 'M07' AND kind = 'expense' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR app_internal.can_read_resource(h, exp_id) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id = exp_id FOR UPDATE;
        IF e.status <> 'confirmed' THEN
            RAISE EXCEPTION 'expense not confirmed' USING ERRCODE = '22023';
        END IF;
        IF p_reason = '' THEN
            RAISE EXCEPTION 'reason required' USING ERRCODE = '22023';
        END IF;
        amt := budget_savings.amount(q->'deltaAmount', e.currency);
        net_amt := budget_savings.expense_net_amount(exp_id);
        IF amt = 0 OR net_amt + amt <= 0 THEN
            RAISE EXCEPTION 'invalid adjustment delta' USING ERRCODE = '22023';
        END IF;
        allocs := q->'allocationsDelta';
        IF jsonb_typeof(allocs) IS DISTINCT FROM 'array' OR jsonb_array_length(allocs) = 0 THEN
            RAISE EXCEPTION 'adjustment allocations required' USING ERRCODE = '22023';
        END IF;
        FOR item IN SELECT * FROM jsonb_array_elements(allocs) LOOP
            sum_alloc := sum_alloc + budget_savings.amount(item->'amount', e.currency);
        END LOOP;
        IF sum_alloc <> amt THEN
            RAISE EXCEPTION 'adjustment allocation mismatch' USING ERRCODE = '22023';
        END IF;

        p_target_id := gen_random_uuid();
        INSERT INTO budget_savings.expense_adjustments(
            id, expense_id, requested_by, delta_amount, currency, adjusted_on, reason,
            before_snapshot, after_snapshot, allocations_delta, status
        ) VALUES (
            p_target_id, exp_id, actor, amt, e.currency, dt, p_reason,
            jsonb_build_object('netAmount', net_amt::TEXT),
            jsonb_build_object('netAmount', (net_amt + amt)::TEXT),
            allocs, 'pending'
        );
        INSERT INTO budget_savings.obligation_approvals(kind, target_id, account_id, decision,
            decided_at)
        SELECT 'adjustment', p_target_id, (d->>'accountId')::UUID,
            CASE WHEN (d->>'accountId')::UUID = actor THEN 'approved'
            ELSE 'pending' END,
            CASE WHEN (d->>'accountId')::UUID = actor THEN clock_timestamp()
            ELSE NULL END
        FROM jsonb_array_elements(allocs) d;
        SELECT count(*) INTO other_pending FROM budget_savings.obligation_approvals oa
        WHERE oa.kind = 'adjustment' AND oa.target_id = p_target_id
            AND oa.decision <> 'approved';
        IF other_pending = 0 THEN
            UPDATE budget_savings.expense_adjustments SET status = 'confirmed', decided_at =
                clock_timestamp() WHERE id = p_target_id;
        END IF;
        INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
            before_value, after_value)
        VALUES (cmd, exp_id, actor, op, p_reason,
            jsonb_build_object('netAmount', net_amt::TEXT),
            jsonb_build_object('adjustmentId', p_target_id, 'delta', amt::TEXT, 'adjustedOn', dt));
        RETURN p_target_id;
    END IF;

    IF op IN ('adjustment.approve', 'adjustment.reject') THEN
        SELECT * INTO adj FROM budget_savings.expense_adjustments WHERE id = p_target_id
            AND status = 'pending' FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE budget_savings.obligation_approvals oa SET
        decision = CASE WHEN op = 'adjustment.approve' THEN 'approved'
            ELSE 'rejected' END,
            reason = p_reason, decided_at = clock_timestamp()
        WHERE oa.kind = 'adjustment' AND oa.target_id = p_target_id
            AND oa.account_id = actor AND oa.decision = 'pending';
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF op = 'adjustment.reject' THEN
            UPDATE budget_savings.expense_adjustments SET status = 'rejected', decided_at =
                clock_timestamp() WHERE id = p_target_id;
        ELSE
            SELECT count(*) INTO other_pending FROM budget_savings.obligation_approvals oa
            WHERE oa.kind = 'adjustment' AND oa.target_id = p_target_id
                AND oa.decision <> 'approved';
            IF other_pending = 0 THEN
                UPDATE budget_savings.expense_adjustments SET status = 'confirmed', decided_at =
                    clock_timestamp() WHERE id = p_target_id;
            END IF;
        END IF;
        RETURN p_target_id;
    END IF;

    RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION budget_savings.change_settlement(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    previous budget_savings.settlements;
    s budget_savings.settlements;
    target UUID;
    outstanding NUMERIC;
    exp_ref UUID := NULLIF(q->>'expenseId', '')::UUID;
    expense_space UUID;
    receiver UUID;
    curr TEXT;
    amt NUMERIC;
    dt DATE;
    is_legacy BOOLEAN := FALSE;
BEGIN
    IF op = 'settlement.create' THEN
        IF btrim(q->>'method') = 'cross_currency' OR q ?| ARRAY['fxRate', 'receivedCurrency',
            'receivedAmount'] THEN
            RAISE EXCEPTION 'invalid method' USING ERRCODE = '22023';
        END IF;
        -- M07-NEW-05: Lock expense resource BEFORE inserting a settlement row.
        IF exp_ref IS NOT NULL THEN
            PERFORM 1 FROM account_platform.resources
            WHERE id = exp_ref AND module = 'M07' AND kind = 'expense'
                AND deleted_at IS NULL
            FOR UPDATE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            SELECT g.space_id INTO expense_space
            FROM account_platform.resource_grants g
            WHERE g.resource_id = exp_ref AND g.revoked_at IS NULL
            ORDER BY g.granted_at DESC
            LIMIT 1;
        END IF;
        IF expense_space IS NOT NULL THEN
            receiver := (q->>'receiverId')::UUID;
            curr := q->>'currency';
            amt := budget_savings.amount(q->'amount', curr);
            dt := COALESCE((q->>'settledOn')::DATE, CURRENT_DATE);
            IF receiver IS NULL OR receiver = actor OR amt <= 0 THEN
                RAISE EXCEPTION 'invalid settlement' USING ERRCODE = '22023';
            END IF;
            IF NOT EXISTS (
                SELECT 1 FROM account_platform.couple_memberships am
                JOIN account_platform.couple_memberships pm ON pm.space_id = am.space_id
                AND pm.account_id = receiver
                WHERE am.space_id = expense_space AND am.account_id = actor
            ) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            SELECT (e.status = 'confirmed' AND e.confirmed_at IS NOT NULL) INTO is_legacy
            FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id = e.id
            WHERE e.id = exp_ref AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,
                exp_ref);
            IF NOT COALESCE(is_legacy, FALSE) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            -- Lock order matches disconnect_space / finalize_expired_space:
            -- check_space_policy locks accounts ORDER BY id FOR SHARE before couple_spaces FOR UPDATE.
            PERFORM budget_savings.check_space_policy(expense_space, is_legacy);
            PERFORM 1 FROM account_platform.resource_grants WHERE resource_id = exp_ref
                AND revoked_at IS NULL FOR SHARE;
            target := gen_random_uuid();
            INSERT INTO budget_savings.settlements(
                id, sender_id, receiver_id, amount, currency, settled_on, method, note, expense_id,
                space_id, status
            ) VALUES (
                target, actor, receiver, amt, curr, dt,
                COALESCE(NULLIF(btrim(COALESCE(q->>'method', '')), ''), 'transfer'),
                COALESCE(q->>'note', ''), exp_ref, expense_space, 'pending'
            );
            SELECT * INTO STRICT s FROM budget_savings.settlements
                WHERE id = target;
        ELSE
            target := budget_savings.change_settlement_0360(h, actor, cmd, q);
            SELECT * INTO STRICT s FROM budget_savings.settlements
                WHERE id = target;
        END IF;
    ELSE
        SELECT * INTO previous FROM budget_savings.settlements
        WHERE id = (q->>'id')::UUID AND actor IN (sender_id, receiver_id) FOR UPDATE;
        IF NOT FOUND OR (op = 'settlement.reverse' AND actor <> previous.receiver_id) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        s := previous;
        target := s.id;
        IF s.expense_id IS NOT NULL THEN
            PERFORM 1 FROM account_platform.resources WHERE id = s.expense_id
                AND deleted_at IS NULL FOR UPDATE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        END IF;
        -- check_space_policy locks accounts ORDER BY id FOR SHARE before couple_spaces FOR UPDATE.
        PERFORM budget_savings.check_space_policy(s.space_id, s.expense_id IS NOT NULL);
        IF s.expense_id IS NOT NULL THEN
            PERFORM 1 FROM account_platform.resource_grants WHERE resource_id = s.expense_id
                AND revoked_at IS NULL FOR SHARE;
        END IF;
    END IF;

    IF op = 'settlement.create' AND expense_space IS NULL THEN
        IF s.expense_id IS NOT NULL THEN
            PERFORM 1 FROM account_platform.resource_grants WHERE resource_id = s.expense_id
                AND revoked_at IS NULL FOR SHARE;
        END IF;
        PERFORM budget_savings.check_space_policy(s.space_id, s.expense_id IS NOT NULL);
    END IF;
    IF budget_savings.settlement_visible(h, s) IS NOT TRUE OR NOT isfinite(s.settled_on) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF op IN ('settlement.create', 'settlement.confirm') THEN
        IF s.expense_id IS NOT NULL THEN
            IF NOT EXISTS (SELECT 1 FROM budget_savings.expenses WHERE id = s.expense_id
                AND currency = s.currency)
                OR budget_savings.expense_remaining(s.expense_id, s.receiver_id, s.space_id) < s.amount
                THEN
                RAISE EXCEPTION 'invalid outstanding' USING ERRCODE = '22023';
            END IF;
        END IF;
        SELECT (x->>'net')::NUMERIC INTO outstanding
        FROM jsonb_array_elements(budget_savings.compute_balances_for_space(h, s.space_id)) x
        WHERE x->>'currency' = s.currency;
        IF outstanding IS NULL OR (CASE WHEN actor = s.receiver_id THEN outstanding
            ELSE -outstanding END) < s.amount THEN
            RAISE EXCEPTION 'invalid outstanding' USING ERRCODE = '22023';
        END IF;
    END IF;
    IF op <> 'settlement.create' THEN
        target := budget_savings.change_settlement_0360(h, actor, cmd, q);
        SELECT * INTO STRICT s FROM budget_savings.settlements WHERE id = target;
    END IF;
    IF s.expense_id IS NOT NULL THEN
        INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
            before_value, after_value)
        VALUES (cmd, s.expense_id, actor, op, COALESCE(NULLIF(btrim(q->>'reason'), ''), op),
            jsonb_build_object('status', previous.status, 'version', previous.version),
            jsonb_build_object('settlementId', s.id, 'status', s.status, 'version', s.version,
            'amount', s.amount::TEXT, 'currency', s.currency));
    END IF;
    RETURN target;
END;
$$;

CREATE FUNCTION budget_savings.change_settlement_0360(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    st_id UUID := (q->>'id')::UUID;
    s budget_savings.settlements;
    orig budget_savings.settlements;
    receiver UUID;
    amt NUMERIC;
    curr TEXT;
    dt DATE;
    exp_ref UUID := NULLIF(q->>'expenseId', '')::UUID;
    sp_id UUID;
    p_reason TEXT := btrim(COALESCE(q->>'reason', ''));
    is_legacy BOOLEAN := FALSE;
BEGIN
    IF op = 'settlement.create' THEN
        receiver := (q->>'receiverId')::UUID;
        curr := q->>'currency';
        amt := budget_savings.amount(q->'amount', curr);
        dt := COALESCE((q->>'settledOn')::DATE, CURRENT_DATE);
        IF receiver IS NULL OR receiver = actor OR amt <= 0 THEN
            RAISE EXCEPTION 'invalid settlement' USING ERRCODE = '22023';
        END IF;
        SELECT cs.id INTO sp_id FROM account_platform.couple_memberships am
        JOIN account_platform.couple_spaces cs ON cs.id = am.space_id
        JOIN account_platform.couple_memberships pm ON pm.space_id = cs.id
            AND pm.account_id = receiver
        WHERE am.account_id = actor
        ORDER BY (cs.state = 'active') DESC, cs.created_at DESC LIMIT 1;
        IF sp_id IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF exp_ref IS NOT NULL THEN
            SELECT (e.status = 'confirmed' AND e.confirmed_at IS NOT NULL) INTO is_legacy
            FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id = e.id
            WHERE e.id = exp_ref AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,
                exp_ref);
            IF NOT COALESCE(is_legacy, FALSE) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        END IF;
        -- DEC-03.A1: During frozen/disconnecting (<=30d), allow ONLY legacy confirmed debt settlement.
        PERFORM budget_savings.check_space_policy(sp_id, is_legacy);
        st_id := gen_random_uuid();
        INSERT INTO budget_savings.settlements(
            id, sender_id, receiver_id, amount, currency, settled_on, method, note, expense_id,
            space_id, status
        ) VALUES (
            st_id, actor, receiver, amt, curr, dt,
            COALESCE(NULLIF(btrim(COALESCE(q->>'method', '')), ''), 'transfer'),
            COALESCE(q->>'note', ''), exp_ref, sp_id, 'pending'
        );
        RETURN st_id;
    END IF;

    SELECT * INTO s FROM budget_savings.settlements WHERE id = st_id FOR UPDATE;
    IF NOT FOUND OR (s.sender_id <> actor AND s.receiver_id <> actor) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF s.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
        RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
    END IF;
    PERFORM budget_savings.check_space_policy(s.space_id, TRUE);

    IF op = 'settlement.confirm' THEN
        -- D11 / AC-M07-25 / AC-M07-75: ONLY receiver may confirm received!
        IF actor <> s.receiver_id OR s.status <> 'pending' THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        -- Cross-currency settlement guard (DEC-04.A3, AC-M07-65).
        IF s.received_currency IS NOT NULL AND s.received_currency <> s.currency
            AND (s.fx_rate IS NULL OR s.received_amount IS NULL) THEN
            RAISE EXCEPTION 'fx rate required' USING ERRCODE = '22023';
        END IF;
        UPDATE budget_savings.settlements SET status = 'confirmed', decided_at = clock_timestamp(),
            decided_by = actor, version = version+1
        WHERE id = st_id;
    ELSIF op IN ('settlement.reject', 'settlement.dispute') THEN
        IF actor <> s.receiver_id OR s.status NOT IN ('pending', 'disputed') THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE budget_savings.settlements SET
        status = CASE WHEN op = 'settlement.reject' THEN 'rejected'
            ELSE 'disputed' END,
            correction_reason = p_reason, decided_at = clock_timestamp(), decided_by = actor,
            version = version + 1
        WHERE id = st_id;
    ELSIF op = 'settlement.cancel' THEN
        IF actor <> s.sender_id OR s.status <> 'pending' THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE budget_savings.settlements SET status = 'cancelled', correction_reason = p_reason,
            decided_at = clock_timestamp(), decided_by = actor, version = version+1
        WHERE id = st_id;
    ELSIF op = 'settlement.reverse' THEN
        -- D12 / AC-M07-27: Reversal keeps confirmed row intact in history and marks reversed via audit reason.
        IF s.status <> 'confirmed' OR p_reason = '' THEN
            RAISE EXCEPTION 'invalid reversal' USING ERRCODE = '22023';
        END IF;
        UPDATE budget_savings.settlements SET status = 'reversed', correction_reason = p_reason,
            version = version+1
        WHERE id = st_id;
        orig := s;
        INSERT INTO budget_savings.settlements(
            id, sender_id, receiver_id, amount, currency, settled_on, method, note, expense_id,
            space_id,
            status, reverses_settlement_id, correction_reason, decided_at, decided_by
        ) VALUES (
            gen_random_uuid(), orig.sender_id, orig.receiver_id, orig.amount, orig.currency,
            CURRENT_DATE,
            orig.method, 'Đảo giao dịch đối soát: ' || p_reason, orig.expense_id, orig.space_id,
            'cancelled', orig.id, p_reason, clock_timestamp(), actor
        );
    ELSE
        RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
    END IF;
    RETURN st_id;
END
$$;

CREATE FUNCTION budget_savings.change_settlement_0363(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    previous budget_savings.settlements;
    s budget_savings.settlements;
    target UUID;
    outstanding NUMERIC;
BEGIN
    IF op = 'settlement.create' THEN
        IF btrim(q->>'method') = 'cross_currency' OR q ?| ARRAY['fxRate', 'receivedCurrency',
            'receivedAmount'] THEN
            RAISE EXCEPTION 'invalid method' USING ERRCODE = '22023';
        END IF;
        target := budget_savings.change_settlement_0360(h, actor, cmd, q);
        SELECT * INTO STRICT s FROM budget_savings.settlements WHERE id = target;
    ELSE
        SELECT * INTO previous FROM budget_savings.settlements
        WHERE id = (q->>'id')::UUID AND actor IN (sender_id, receiver_id) FOR UPDATE;
        IF NOT FOUND OR (op = 'settlement.reverse' AND actor <> previous.receiver_id) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        s := previous;
        target := s.id;
    END IF;
    IF s.expense_id IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resources WHERE id = s.expense_id
            AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        PERFORM 1 FROM account_platform.resource_grants WHERE resource_id = s.expense_id
            AND revoked_at IS NULL FOR SHARE;
    END IF;
    PERFORM 1 FROM account_platform.couple_spaces WHERE id = s.space_id FOR UPDATE;
    PERFORM budget_savings.check_space_policy(s.space_id, s.expense_id IS NOT NULL);
    IF budget_savings.settlement_visible(h, s) IS NOT TRUE OR NOT isfinite(s.settled_on) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF op IN ('settlement.create', 'settlement.confirm') THEN
        IF s.expense_id IS NOT NULL THEN
            IF NOT EXISTS (SELECT FROM budget_savings.expenses WHERE id = s.expense_id
                AND currency = s.currency)
                OR budget_savings.expense_remaining(s.expense_id, s.receiver_id, s.space_id) < s.amount
                THEN
                RAISE EXCEPTION 'invalid outstanding' USING ERRCODE = '22023';
            END IF;
        END IF;
        SELECT (x->>'net')::NUMERIC INTO outstanding FROM jsonb_array_elements(budget_savings.compute_balances
            (h)) x
        WHERE x->>'currency' = s.currency;
        IF outstanding IS NULL OR (CASE WHEN actor = s.receiver_id THEN outstanding
            ELSE -outstanding END) < s.amount THEN
            RAISE EXCEPTION 'invalid outstanding' USING ERRCODE = '22023';
        END IF;
    END IF;
    IF op <> 'settlement.create' THEN
        target := budget_savings.change_settlement_0360(h, actor, cmd, q);
        SELECT * INTO STRICT s FROM budget_savings.settlements WHERE id = target;
    END IF;
    IF s.expense_id IS NOT NULL THEN
        INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
            before_value, after_value)
        VALUES (cmd, s.expense_id, actor, op, COALESCE(NULLIF(btrim(q->>'reason'), ''), op),
            jsonb_build_object('status', previous.status, 'version', previous.version),
            jsonb_build_object('settlementId', s.id, 'status', s.status, 'version', s.version,
            'amount', s.amount::TEXT, 'currency', s.currency));
    END IF;
    RETURN target;
END
$$;

CREATE FUNCTION budget_savings.create_personal_visit_expense(h TEXT, visit UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(h);
    result UUID := gen_random_uuid();
    amount NUMERIC := (q->>'amount')::NUMERIC;
    currency TEXT := q->>'currency';
BEGIN
    IF actor IS NULL OR q->'confirmed' IS DISTINCT FROM 'true'::JSONB
        OR COALESCE(q->>'payer', '') NOT IN ('self', actor::TEXT) OR amount IS NULL
        OR amount <= 0
        OR amount <> trunc(amount, budget_savings.currency_scale(currency))
        OR NOT isfinite((q->>'date')::DATE) OR amount >= 10000000000000000
        OR currency IS NULL OR currency !~ '^[A-Z]{3}$' THEN
        RAISE EXCEPTION 'invalid expense' USING ERRCODE = '22023';
    END IF;
    PERFORM food_places.require_access(h, visit, 'visit', 'edit');
    INSERT INTO account_platform.resources(id, module, kind, owner_id)
        VALUES (result, 'M07', 'expense', actor);
    INSERT INTO budget_savings.expenses(id, title, amount, currency, spent_on, payer_id, status,
        confirmed_at, notes)
    VALUES (result, q->>'title', amount, currency, (q->>'date')::DATE, actor, 'confirmed',
        clock_timestamp(), COALESCE(q->>'notes', ''));
    INSERT INTO budget_savings.expense_payments VALUES (result, actor, amount);
    INSERT INTO budget_savings.expense_allocations VALUES (result, actor, amount);
    INSERT INTO budget_savings.expense_sources VALUES (result, visit, 'visit', actor);
    RETURN result;
END
$_$;

CREATE FUNCTION budget_savings.expense_refund_status(p_expense_id UUID)
RETURNS TEXT
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE
    WHEN COALESCE(ref.total, 0) = 0 THEN 'none'
    WHEN ref.total >= e.amount + COALESCE(adj.total, 0) THEN 'full'
    ELSE 'partial'
    END
    FROM budget_savings.expenses e
    LEFT JOIN (
        SELECT expense_id, sum(amount) AS total FROM budget_savings.expense_refunds
        WHERE expense_id = p_expense_id AND status = 'confirmed' GROUP BY expense_id
    ) ref ON ref.expense_id = e.id
    LEFT JOIN (
        SELECT expense_id, sum(delta_amount) AS total FROM budget_savings.expense_adjustments
        WHERE expense_id = p_expense_id AND status = 'confirmed' GROUP BY expense_id
    ) adj ON adj.expense_id = e.id
    WHERE e.id = p_expense_id
$$;

CREATE FUNCTION budget_savings.expense_position(expense UUID, person UUID)
RETURNS NUMERIC
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(sum(amount), 0) FROM (
        SELECT amount FROM budget_savings.expense_payments WHERE expense_id = expense
        AND payer_id = person
        UNION ALL SELECT -amount FROM budget_savings.expense_allocations
        WHERE expense_id = expense AND account_id = person
        UNION ALL SELECT a.delta_amount FROM budget_savings.expense_adjustments a
        JOIN budget_savings.change_context c ON c.change_id = a.id
        WHERE a.expense_id = expense AND a.status = 'confirmed' AND c.paid_by = person
        UNION ALL SELECT -(d->>'amount')::NUMERIC FROM budget_savings.expense_adjustments a,
        jsonb_array_elements(a.allocations_delta) d
        WHERE a.expense_id = expense AND a.status = 'confirmed' AND (d->>'accountId')::UUID = person
        UNION ALL SELECT -amount FROM budget_savings.expense_refunds
        WHERE expense_id = expense AND status = 'confirmed' AND refunded_to = person
        UNION ALL SELECT (d->>'amount')::NUMERIC FROM budget_savings.expense_refunds f,
        jsonb_array_elements(f.allocations) d
        WHERE f.expense_id = expense AND f.status = 'confirmed' AND (d->>'accountId')::UUID = person
    ) changes
$$;

CREATE FUNCTION budget_savings.link_visit_expense(h TEXT, visit UUID, expense UUID)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
BEGIN
    PERFORM food_places.require_access(h, visit, 'visit', 'edit');
    IF NOT EXISTS (SELECT FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id =
        e.id
        WHERE e.id = expense AND e.status = 'confirmed' AND r.module = 'M07'
        AND r.kind = 'expense'
        AND r.owner_id = actor AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, r.id))
        THEN
        RAISE EXCEPTION 'expense unavailable' USING ERRCODE = '42501';
    END IF;
    INSERT INTO budget_savings.expense_sources VALUES (expense, visit, 'visit', actor) ON CONFLICT
        DO NOTHING;
    RETURN expense;
END
$$;

CREATE FUNCTION budget_savings.settlement_visible(h TEXT, s budget_savings.settlements)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT app_internal.session_actor(h) IN (s.sender_id, s.receiver_id)
        AND CASE WHEN s.expense_id IS NULL THEN budget_savings.reconciliation_open(s.space_id, NULL)
    ELSE budget_savings.debt_visible(h, s.expense_id, s.space_id) END
$$;

CREATE FUNCTION budget_savings.sync_expense_parties(
    p_expense_id UUID,
    p_owner_id UUID,
    p_amount NUMERIC,
    p_currency TEXT,
    p_payments JSONB,
    p_split_method TEXT,
    p_participants JSONB,
    p_remainder_assignee UUID,
    p_draft BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    pay_item JSONB;
    pay_acct UUID;
    pay_amt NUMERIC;
    pay_sum NUMERIC := 0;
    primary_payer UUID := p_owner_id;
    seen_payers UUID[] := ARRAY[]::UUID[];
    split_res JSONB;
    share_item JSONB;
    alloc_sum NUMERIC := 0;
    other_count INTEGER := 0;
BEGIN
    DELETE FROM budget_savings.expense_payments WHERE expense_id = p_expense_id;
    IF jsonb_typeof(p_payments) = 'array' AND jsonb_array_length(p_payments) > 0 THEN
        FOR pay_item IN SELECT * FROM jsonb_array_elements(p_payments) LOOP
            pay_acct := (pay_item->>'accountId')::UUID;
            pay_amt := budget_savings.amount(pay_item->'amount', p_currency);
            IF pay_acct IS NULL OR pay_amt <= 0 OR pay_acct = ANY(seen_payers) THEN
                RAISE EXCEPTION 'invalid payment' USING ERRCODE = '22023';
            END IF;
            IF NOT EXISTS (SELECT 1 FROM account_platform.accounts
                WHERE id = pay_acct AND state = 'active') THEN
                RAISE EXCEPTION 'invalid payer account' USING ERRCODE = '22023';
            END IF;
            IF jsonb_array_length(to_jsonb(seen_payers)) = 0 THEN
                primary_payer := pay_acct;
            END IF;
            seen_payers := array_append(seen_payers, pay_acct);
            pay_sum := pay_sum + pay_amt;
            INSERT INTO budget_savings.expense_payments(expense_id, payer_id, amount)
                VALUES (p_expense_id, pay_acct, pay_amt);
        END LOOP;
        IF NOT p_draft AND pay_sum <> p_amount THEN
            RAISE EXCEPTION 'payment mismatch' USING ERRCODE = '22023';
        END IF;
    ELSIF NOT p_draft THEN
        RAISE EXCEPTION 'payment required' USING ERRCODE = '22023';
    END IF;

    DELETE FROM budget_savings.expense_allocations WHERE expense_id = p_expense_id;
    IF jsonb_typeof(p_participants) = 'array' AND jsonb_array_length(p_participants) > 0 THEN
        split_res := budget_savings.compute_split(p_amount, p_currency, p_split_method,
            p_participants, p_remainder_assignee);
        IF NOT p_draft AND (split_res->>'needsRemainderChoice')::BOOLEAN THEN
            RAISE EXCEPTION 'remainder choice required' USING ERRCODE = '22023';
        END IF;
        FOR share_item IN SELECT * FROM jsonb_array_elements(split_res->'shares') LOOP
            IF NOT EXISTS (SELECT 1 FROM account_platform.accounts
                WHERE id = (share_item->>'accountId')::UUID AND state = 'active') THEN
                RAISE EXCEPTION 'invalid beneficiary account' USING ERRCODE = '22023';
            END IF;
            IF (share_item->>'amount')::NUMERIC > 0 THEN
                alloc_sum := alloc_sum + (share_item->>'amount')::NUMERIC;
                INSERT INTO budget_savings.expense_allocations(expense_id, account_id, amount)
                VALUES (p_expense_id, (share_item->>'accountId')::UUID, (share_item->>'amount')::NUMERIC);
                IF (share_item->>'accountId')::UUID <> p_owner_id THEN
                    other_count := other_count + 1;
                END IF;
            END IF;
        END LOOP;
        IF NOT p_draft AND alloc_sum <> p_amount THEN
            RAISE EXCEPTION 'allocation mismatch' USING ERRCODE = '22023';
        END IF;
    ELSIF NOT p_draft THEN
        INSERT INTO budget_savings.expense_allocations(expense_id, account_id, amount)
        VALUES (p_expense_id, p_owner_id, p_amount);
        split_res := jsonb_build_object(
            'method', 'equal', 'currency', p_currency, 'total', p_amount::TEXT,
            'remainder', '0', 'needsRemainderChoice', FALSE,
            'shares', jsonb_build_array(jsonb_build_object('accountId', p_owner_id, 'amount',
            p_amount::TEXT))
        );
    END IF;

    UPDATE budget_savings.expenses SET payer_id = primary_payer WHERE id = p_expense_id;
    RETURN jsonb_build_object('split', COALESCE(split_res, '{}'::JSONB), 'otherCount', other_count);
END
$$;

CREATE FUNCTION budget_savings.trip_expense(h TEXT, trip UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID := COALESCE((q->>'source')::UUID, trip);
    kind TEXT;
    expense UUID := (q->>'expense')::UUID;
    amount NUMERIC := (q->>'amount')::NUMERIC;
BEGIN
    PERFORM travel_planner.require_trip_access(h, trip, 'edit');
    IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    SELECT r.kind INTO kind FROM account_platform.resources r
    WHERE r.id = target AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, target)
        AND r.id IN (SELECT travel_planner.expense_targets(h, trip)) FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF q->>'op' = 'expense.create' THEN
        IF q->>'payer' IS DISTINCT FROM 'self' OR amount IS NULL OR amount <= 0
            OR amount >= 1e16
            OR amount <> trunc(amount, budget_savings.currency_scale(q->>'currency'))
            OR NOT isfinite((q->>'date')::DATE) THEN
            RAISE EXCEPTION 'invalid amount' USING ERRCODE = '22023';
        END IF;
        expense := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (expense, 'M07', 'expense', actor);
        INSERT INTO budget_savings.expenses(id, title, amount, currency, spent_on, payer_id, status,
            confirmed_at, notes)
        VALUES (expense, q->>'title', amount, q->>'currency', (q->>'date')::DATE, actor, 'confirmed',
            clock_timestamp(), '');
        INSERT INTO budget_savings.expense_payments VALUES (expense, actor, amount);
        INSERT INTO budget_savings.expense_allocations VALUES (expense, actor, amount);
    ELSE
        PERFORM FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id = e.id
        WHERE e.id = expense AND r.owner_id = actor AND e.status = 'confirmed'
            AND r.deleted_at IS NULL
            AND app_internal.can_read_resource(h, r.id) FOR UPDATE OF e, r;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'expense unavailable' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF q->>'op' = 'expense.unlink' THEN
        DELETE FROM budget_savings.expense_sources WHERE expense_id = expense
            AND source_id = target;
    ELSE
        INSERT INTO budget_savings.expense_sources VALUES (expense, target, kind, actor) ON CONFLICT
            DO NOTHING;
    END IF;
    RETURN expense;
END
$$;

CREATE FUNCTION budget_savings.expense_details_0361(h TEXT, e budget_savings.expenses)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', e.id,
        'title', e.title,
        'amount', round(e.amount, budget_savings.currency_scale(e.currency))::TEXT,
        'netAmount', round(budget_savings.expense_net_amount(e.id), budget_savings.currency_scale(e.currency))::TEXT,
        'refundStatus', budget_savings.expense_refund_status(e.id),
        'currency', e.currency,
        'spentOn', e.spent_on,
        'status', e.status,
        'notes', e.notes,
        'spaceId', e.space_id,
        'categoryId', e.category_id,
        'categoryLabel', (SELECT c.label FROM budget_savings.categories c
        WHERE c.id = e.category_id),
        'splitMethod', e.split_method,
        'splitConfig', e.split_config,
        'version', r.version,
        'updatedAt', e.updated_at,
        'confirmedAt', e.confirmed_at,
        'owner', r.owner_id = a.actor,
        'editable', r.owner_id = a.actor OR COALESCE(g.role = 'editor', FALSE),
        'shared', g.id IS NOT NULL,
        'grantId', CASE WHEN r.owner_id = a.actor THEN g.id END,
        'partner', CASE WHEN r.owner_id = a.actor AND g.id IS NULL THEN (
        SELECT jsonb_build_object('recipient', recipient_id, 'space', space_id, 'name',
        recipient_name)
        FROM app_internal.resource_sharing_options(h, e.id) WHERE role = 'editor' LIMIT 1) END,
        'receipt', CASE WHEN e.receipt_media_id IS NULL THEN NULL
        WHEN app_internal.can_read_resource(h, e.receipt_media_id)
        THEN jsonb_build_object('id', e.receipt_media_id, 'accessible', TRUE)
        ELSE jsonb_build_object('accessible', FALSE) END,
        'payments', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'accountId', p.payer_id,
        'mine', p.payer_id = a.actor,
        'amount', round(p.amount, budget_savings.currency_scale(e.currency))::TEXT
    ) ORDER BY (p.payer_id = a.actor) DESC, p.payer_id)
        FROM budget_savings.expense_payments p WHERE p.expense_id = e.id
    ), '[]'),
        'allocations', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'accountId', al.account_id,
        'mine', al.account_id = a.actor,
        'amount', round(al.amount, budget_savings.currency_scale(e.currency))::TEXT,
        'approval', (
        SELECT jsonb_build_object(
        'decision', ap.decision,
        'reason', ap.reason,
        'decidedAt', ap.decided_at,
        'expenseVersion', ap.expense_version
    )
        FROM budget_savings.expense_approvals ap
        WHERE ap.expense_id = e.id AND ap.beneficiary_id = al.account_id
        AND ap.expense_version = r.version
        LIMIT 1
    )
    ) ORDER BY (al.account_id = a.actor) DESC, al.account_id)
        FROM budget_savings.expense_allocations al WHERE al.expense_id = e.id
    ), '[]'),
        'sources', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'sourceId', s.source_id,
        'kind', s.source_kind,
        'accessible', TRUE
    ) ORDER BY s.source_kind, s.source_id)
        FROM budget_savings.expense_sources s
        WHERE s.expense_id = e.id AND app_internal.can_read_resource(h, s.source_id)
    ), '[]'),
        'unavailableSourceCount', (
        SELECT count(*)::INTEGER FROM budget_savings.expense_sources s
        WHERE s.expense_id = e.id AND NOT app_internal.can_read_resource(h, s.source_id)
    ),
        'duplicateWarning', EXISTS (
        SELECT 1 FROM budget_savings.expenses o
        JOIN account_platform.resources orr ON orr.id = o.id
        WHERE o.id <> e.id AND orr.deleted_at IS NULL AND o.status <> 'void'
        AND o.currency = e.currency AND o.amount = e.amount AND o.spent_on = e.spent_on
        AND lower(btrim(o.title)) = lower(btrim(e.title))
        AND app_internal.can_read_resource(h, o.id)
    ),
        'myPendingApproval', EXISTS (
        SELECT 1 FROM budget_savings.expense_approvals ap
        WHERE ap.expense_id = e.id AND ap.beneficiary_id = a.actor
        AND ap.expense_version = r.version AND ap.decision = 'pending'
    ),
        'history', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'commandId', hi.command_id,
        'action', hi.action,
        'at', hi.recorded_at,
        'mine', hi.actor_id = a.actor,
        'reason', hi.reason,
        'before', hi.before_value,
        'after', hi.after_value
    ) ORDER BY hi.recorded_at DESC, hi.command_id DESC)
        FROM budget_savings.history hi WHERE hi.resource_id = e.id
    ), '[]')
    )
    FROM account_platform.resources r
    CROSS JOIN (SELECT app_internal.session_actor(h) actor) a
    LEFT JOIN account_platform.resource_grants g ON g.resource_id = r.id
        AND g.revoked_at IS NULL
    WHERE r.id = e.id AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, r.id)
$$;

CREATE FUNCTION budget_savings.expense_remaining(expense UUID, person UUID, pair_id UUID)
RETURNS NUMERIC
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT budget_savings.expense_position(expense, person)-COALESCE((
        SELECT sum(CASE WHEN receiver_id = person THEN amount ELSE -amount END)
        FROM budget_savings.settlements WHERE expense_id = expense
        AND status = 'confirmed' AND space_id = pair_id
    ), 0)
$$;

CREATE FUNCTION budget_savings.expense_details(h TEXT, e budget_savings.expenses)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT budget_savings.expense_details_0361(h, e) || jsonb_build_object(
        -- Only the owner who made the link gets a warning about their deleted source.
        'unavailableSourceCount', (SELECT count(*) FROM budget_savings.expense_sources x
        JOIN account_platform.resources sr ON sr.id = x.source_id
        WHERE x.expense_id = e.id AND x.linked_by = u.actor AND sr.owner_id = u.actor
        AND sr.deleted_at IS NOT NULL),
        'spaceId', CASE WHEN app_internal.can_read_resource(h, e.space_id) THEN e.space_id END,
        'categoryId', cat.id, 'categoryLabel', cat.label,
        'tripIds', COALESCE((
        SELECT jsonb_agg(DISTINCT t.id ORDER BY t.id)
        FROM budget_savings.expense_sources s
        LEFT JOIN travel_planner.activities a ON a.id = s.source_id
        LEFT JOIN travel_planner.bookings b ON b.id = s.source_id
        LEFT JOIN travel_planner.activity_visit_links v ON v.visit_id = s.source_id
        LEFT JOIN travel_planner.activities linked ON linked.id = v.activity_id
        JOIN travel_planner.trips t ON t.id IN (s.source_id, a.trip_id, b.trip_id, linked.trip_id)
        WHERE s.expense_id = e.id AND app_internal.can_read_resource(h, s.source_id)
        AND app_internal.can_read_resource(h, t.id)
        AND s.source_id IN (SELECT travel_planner.expense_targets(h, t.id))
    ), '[]')
    )
    FROM (SELECT app_internal.session_actor(h) actor) u
    LEFT JOIN budget_savings.categories cat ON cat.id = e.category_id
        AND (cat.is_builtin OR cat.owner_id = u.actor)
$$;
