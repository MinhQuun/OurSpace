-- Budget Savings / Commands

CREATE FUNCTION app_internal.write_budget_savings(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    r account_platform.resources;
    before_change JSONB;
    after_change JSONB;
    requested TEXT := q->>'scope';
    permission UUID;
    prior app_internal.command_receipts;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    op TEXT := q->>'op';
BEGIN

    IF op IS NOT NULL AND op NOT IN ('expense.trash', 'expense.restore', 'export.create',
        'export.permission') THEN
        target := app_internal.write_budget_savings_0361(h, cmd, q);
        PERFORM budget_savings.check_command_result(h, actor, q, target);
        RETURN target;
    END IF;
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR op IS NULL OR octet_length(q::TEXT) > 64000 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('money:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = h
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    -- The command receipt does not authorize a new shared export after disconnect.
    IF op = 'export.create' AND requested = 'shared' THEN
        PERFORM 1 FROM account_platform.couple_spaces cs
        JOIN account_platform.couple_memberships m ON m.space_id = cs.id
        JOIN account_platform.couple_memberships peer ON peer.space_id = cs.id
            AND peer.account_id <> actor
        JOIN account_platform.accounts a ON a.id = peer.account_id
        WHERE m.account_id = actor AND cs.state = 'active' AND a.state = 'active'
        FOR SHARE OF cs, a;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M07' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF op = 'export.create' THEN
            PERFORM app_internal.read_budget_savings(h, jsonb_build_object('view', 'download', 'id',
                prior.result_ref));
        ELSIF op <> 'expense.trash' AND app_internal.can_read_resource(h, prior.result_ref) IS NOT
            TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;

    IF op = 'export.create' THEN
        IF requested IS NULL OR requested NOT IN ('personal', 'shared')
            OR q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'invalid scope' USING ERRCODE = '22023';
        END IF;
        target := gen_random_uuid();
        INSERT INTO account_platform.export_jobs(id, account_id, scope, status, result_ref,
            completed_at)
        VALUES (target, actor, requested, 'completed', 'm07.budget_savings:' || target,
            clock_timestamp());
        INSERT INTO budget_savings.export_requests(job_id, manifest)
        SELECT target, COALESCE(jsonb_agg(x.fingerprint), '[]') FROM budget_savings.export_rows(h,
            requested) x;
    ELSIF op = 'expense.restore' THEN
        UPDATE account_platform.trashed_items SET state = 'restored'
        WHERE owner_id = actor AND source_module = 'M07' AND source_type = 'expense'
            AND id = (q->>'id')::UUID AND state = 'trashed' AND expires_at > clock_timestamp()
        RETURNING source_id INTO target;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    ELSE
        target := (q->>'id')::UUID;
        SELECT * INTO r FROM account_platform.resources WHERE module = 'M07'
            AND id = target
            AND owner_id = actor AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR app_internal.can_read_resource(h, target) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
        IF op = 'export.permission' THEN
            SELECT g.id INTO permission FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces cs ON cs.id = g.space_id
                AND cs.state = 'active'
            WHERE g.id = (q->>'grant')::UUID AND g.resource_id = target
                AND g.revoked_at IS NULL FOR SHARE;
            IF NOT FOUND OR jsonb_typeof(q->'allowed') IS DISTINCT
                FROM 'boolean' THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            IF (SELECT revision FROM budget_savings.export_permissions
                WHERE grant_id = permission)
            IS DISTINCT FROM (q->>'revision')::UUID THEN
                RAISE EXCEPTION 'stale version: export permission'
                    USING ERRCODE = '40001';
            END IF;
            before_change := jsonb_build_object('allowed', COALESCE((
                SELECT allowed FROM budget_savings.export_permissions
                WHERE grant_id = permission), FALSE));
            INSERT INTO budget_savings.export_permissions(grant_id, allowed)
                VALUES (permission, (q->>'allowed')::BOOLEAN)
            ON CONFLICT(grant_id) DO UPDATE SET allowed = excluded.allowed, revision =
                gen_random_uuid();
            after_change := jsonb_build_object('allowed', q->'allowed');
        ELSE
            IF r.kind <> 'expense' OR NULLIF(btrim(q->>'reason'), '') IS NULL
                OR length(q->>'reason') > 500 THEN
                RAISE EXCEPTION 'invalid deletion' USING ERRCODE = '22023';
            END IF;
            IF EXISTS (SELECT FROM budget_savings.settlements WHERE expense_id = target)
                OR EXISTS (SELECT FROM budget_savings.expense_refunds
                WHERE expense_id = target)
                OR EXISTS (SELECT FROM budget_savings.expense_adjustments
                WHERE expense_id = target)
                OR EXISTS (SELECT FROM budget_savings.expenses e WHERE e.id = target
                AND e.status = 'confirmed' AND (
                EXISTS (SELECT FROM budget_savings.expense_payments
                WHERE expense_id = target AND payer_id <> actor)
                OR EXISTS (SELECT FROM budget_savings.expense_allocations
                WHERE expense_id = target AND account_id <> actor)))
            THEN
                RAISE EXCEPTION 'conflict: reconciliation required'
                    USING ERRCODE = '23505';
            END IF;
            INSERT INTO account_platform.trashed_items(owner_id, source_module, source_type,
                source_id, title_key, expires_at)
            SELECT actor, 'M07', 'expense', target, title, clock_timestamp()+INTERVAL '720 hours'
            FROM budget_savings.expenses WHERE id = target;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
            WHERE resource_id = target AND revoked_at IS NULL;
            UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version+
                1 WHERE id = target;
            before_change := jsonb_build_object('version', r.version, 'deleted', FALSE);
            after_change := jsonb_build_object('version', r.version+1, 'deleted', TRUE);
        END IF;
        INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason,
            before_value, after_value)
        VALUES (cmd, target, actor, op, COALESCE(q->>'reason', op), before_change, after_change);
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M07', op, fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M07', op, target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_budget_savings_0358(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR q->>'op' IS NULL OR octet_length(q::TEXT) > 64000 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('money:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = h
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M07' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF app_internal.can_read_resource(h, prior.result_ref) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF q->>'op' LIKE 'space.%' THEN
        target := budget_savings.change_space(h, actor, cmd, q);
    ELSE
        target := budget_savings.change_fund(h, actor, cmd, q);
    END IF;
    IF app_internal.session_actor(h) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M07', q->>'op', fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M07', q->>'op', target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_budget_savings_0359(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    op TEXT := q->>'op';
BEGIN
    IF op IS NOT NULL AND op NOT LIKE 'expense.%' AND op NOT LIKE 'category.%' THEN
        RETURN app_internal.write_budget_savings_0358(h, cmd, q);
    END IF;
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR op IS NULL OR octet_length(q::TEXT) > 64000 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('money:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = h
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M07' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF op NOT LIKE 'category.%' AND app_internal.can_read_resource(h, prior.result_ref) IS NOT
            TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF op LIKE 'category.%' THEN
        target := budget_savings.change_category(actor, q);
    ELSE
        target := budget_savings.change_expense(h, actor, cmd, q);
    END IF;
    IF app_internal.session_actor(h) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M07', op, fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M07', op, target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_budget_savings_0360(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    op TEXT := q->>'op';
BEGIN
    IF op IS NOT NULL AND op NOT LIKE 'settlement.%' AND op NOT LIKE 'refund.%'
        AND op NOT LIKE 'adjustment.%' AND op <> 'expense.void' THEN
        RETURN app_internal.write_budget_savings_0359(h, cmd, q);
    END IF;
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR op IS NULL OR octet_length(q::TEXT) > 64000 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('money:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = h
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M07' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF op LIKE 'settlement.%' THEN
        target := budget_savings.change_settlement(h, actor, cmd, q);
    ELSE
        target := budget_savings.change_refund_or_adjust(h, actor, cmd, q);
    END IF;
    IF app_internal.session_actor(h) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M07', op, fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M07', op,
        COALESCE(
        (SELECT r.id FROM account_platform.resources r WHERE r.id = target),
        NULLIF(q->>'expenseId', '')::UUID,
        (SELECT st.space_id FROM budget_savings.settlements st WHERE st.id = target),
        (SELECT rf.expense_id FROM budget_savings.expense_refunds rf
        WHERE rf.id = target),
        (SELECT aj.expense_id FROM budget_savings.expense_adjustments aj
        WHERE aj.id = target),
        target
    ));
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_budget_savings_0361(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    op TEXT := q->>'op';
BEGIN

    IF op IS NOT NULL AND op NOT LIKE 'budget.%' AND op NOT LIKE 'recurring.%'
        AND op <> 'fx.save' AND op NOT IN ('settlement.create_cross_currency', 'settlement.confirm')
        THEN
        RETURN app_internal.write_budget_savings_0360(h, cmd, q);
    END IF;
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR op IS NULL OR octet_length(q::TEXT) > 64000 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('money:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = h
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M07' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF op = 'settlement.confirm' THEN
        PERFORM budget_savings.check_fx_confirmation(h, actor, q);
        RETURN app_internal.write_budget_savings_0360(h, cmd, q);
    END IF;
    target := budget_savings.change_planning(h, actor, cmd, q);
    IF app_internal.session_actor(h) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M07', op, fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M07', op,
        COALESCE(
        (SELECT r.id FROM account_platform.resources r WHERE r.id = target),
        (SELECT c.rule_id FROM budget_savings.recurring_candidates c
        WHERE c.id = target),
        (SELECT st.space_id FROM budget_savings.settlements st WHERE st.id = target),
        actor
    ));
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;
