-- Budget Savings / Accounts

CREATE FUNCTION budget_savings.change_planning(h TEXT, actor UUID, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    op TEXT := q->>'op';
    target_id UUID := (q->>'id')::UUID;
    b budget_savings.budgets;
    rr budget_savings.recurring_rules;
    cand budget_savings.recurring_candidates;
    r account_platform.resources;
    amt NUMERIC;
    curr TEXT;
    p_start DATE;
    p_end DATE;
    due DATE;
    p_key TEXT;
    exp_id UUID;
    sp_id UUID;
    fx_id UUID;
    periods INTEGER;
    thresholds INTEGER[];
    ZONE TEXT := COALESCE(NULLIF(q->>'timezone', ''), 'Asia/Ho_Chi_Minh');
    cat UUID := NULLIF(q->>'categoryId', '')::UUID;
    trip UUID := NULLIF(q->>'tripId', '')::UUID;
    space UUID := NULLIF(q->>'spaceId', '')::UUID;
    template_data JSONB;
BEGIN
    IF NOT EXISTS (SELECT FROM pg_timezone_names WHERE name = ZONE) THEN
        RAISE EXCEPTION 'invalid timezone' USING ERRCODE = '22023';
    END IF;
    IF cat IS NOT NULL AND NOT EXISTS (SELECT FROM budget_savings.categories c
        WHERE c.id = cat AND NOT c.is_archived AND (c.is_builtin OR c.owner_id = actor)) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF trip IS NOT NULL AND NOT EXISTS (SELECT FROM travel_planner.trips t
        JOIN account_platform.resources tr ON tr.id = t.id AND tr.deleted_at IS NULL
        WHERE t.id = trip AND app_internal.can_read_resource(h, t.id)) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF space IS NOT NULL AND NOT EXISTS (SELECT FROM budget_savings.spaces sp
        JOIN account_platform.resources sr ON sr.id = sp.id WHERE sp.id = space
        AND sr.owner_id = actor
        AND sp.state = 'active' AND sr.deleted_at IS NULL) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF op IN ('budget.create', 'budget.edit') THEN
        SELECT array_agg(DISTINCT x::INTEGER ORDER BY x::INTEGER) INTO thresholds
        FROM jsonb_array_elements_text(COALESCE(q->'alertThresholds', '[80,100]')) x;
        IF thresholds IS NULL OR (q->>'scope' = 'category') IS DISTINCT
            FROM (cat IS NOT NULL)
            OR (q->>'scope' = 'trip') IS DISTINCT FROM (trip IS NOT NULL)
            OR (q->>'scope' = 'monthly' AND (extract(day FROM (q->>'periodStart')::DATE) <> 1
            OR
            (q->>'periodEnd')::DATE <> ((q->>'periodStart')::DATE+INTERVAL '1 month - 1 day')::DATE))
            THEN
            RAISE EXCEPTION 'invalid scope' USING ERRCODE = '22023';
        END IF;
    END IF;
    IF op IN ('budget.close', 'budget.archive', 'budget.edit', 'recurring.pause', 'recurring.resume',
        'recurring.end', 'recurring.edit') THEN
        SELECT * INTO r FROM account_platform.resources WHERE id = target_id
            AND module = 'M07'
            AND kind = split_part(op, '.', 1) AND owner_id = actor
            AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
    END IF;
    IF op IN ('budget.create', 'budget.edit') THEN
        curr := q->>'currency';
        amt := budget_savings.amount(q->'limitAmount', curr);
        p_start := (q->>'periodStart')::DATE;
        p_end := (q->>'periodEnd')::DATE;
        IF amt <= 0 OR NOT isfinite(p_start) OR NOT isfinite(p_end)
            OR p_start IS NULL OR p_end IS NULL OR p_end < p_start THEN
            RAISE EXCEPTION 'invalid budget' USING ERRCODE = '22023';
        END IF;
        IF op = 'budget.edit' THEN
            UPDATE budget_savings.budgets SET title = btrim(q->>'title'), scope = q->>'scope',
                currency = curr,
                limit_amount = amt, period_start = p_start, period_end = p_end, timezone = ZONE,
                category_id = cat,
                trip_id = trip, space_id = space, alert_thresholds = thresholds, updated_at =
                clock_timestamp()
            WHERE id = target_id AND status = 'active';
            IF NOT FOUND THEN
                RAISE EXCEPTION 'invalid budget state' USING ERRCODE = '22023';
            END IF;
            UPDATE account_platform.resources SET version = version+1
                WHERE id = target_id;
            RETURN target_id;
        END IF;
        target_id := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (target_id, 'M07', 'budget', actor);
        INSERT INTO budget_savings.budgets(
            id, title, scope, currency, limit_amount, period_start, period_end, timezone,
            category_id, trip_id, space_id, alert_thresholds
        ) VALUES (
            target_id, btrim(q->>'title'), q->>'scope', curr, amt, p_start, p_end,
            COALESCE(NULLIF(q->>'timezone', ''), 'Asia/Ho_Chi_Minh'),
            NULLIF(q->>'categoryId', '')::UUID, NULLIF(q->>'tripId', '')::UUID, NULLIF(q->>'spaceId',
            '')::UUID,
            thresholds
        );
        RETURN target_id;
    ELSIF op = 'budget.close' THEN
        SELECT * INTO r FROM account_platform.resources WHERE id = target_id
            AND module = 'M07' AND kind = 'budget' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR r.owner_id <> actor THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO STRICT b FROM budget_savings.budgets WHERE id = target_id FOR UPDATE;
        IF b.status <> 'active' THEN
            RAISE EXCEPTION 'invalid budget state' USING ERRCODE = '22023';
        END IF;
        UPDATE budget_savings.budgets SET
        status = 'closed', closed_snapshot = budget_savings.budget_usage(h, b),
            closed_at = clock_timestamp(), updated_at = clock_timestamp()
        WHERE id = target_id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target_id;
        RETURN target_id;
    ELSIF op = 'budget.archive' THEN
        SELECT * INTO r FROM account_platform.resources WHERE id = target_id
            AND module = 'M07' AND kind = 'budget' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR r.owner_id <> actor THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        UPDATE budget_savings.budgets SET status = 'archived', updated_at = clock_timestamp()
            WHERE id = target_id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target_id;
        RETURN target_id;
    ELSIF op IN ('recurring.create', 'recurring.edit') THEN
        curr := q->>'currency';
        amt := budget_savings.amount(q->'amount', curr);
        IF amt <= 0 OR (q->>'anchorDate')::DATE IS NULL THEN
            RAISE EXCEPTION 'invalid recurring rule' USING ERRCODE = '22023';
        END IF;
        template_data := jsonb_build_object('title', btrim(q->>'title'), 'categoryId', cat,
            'splitMethod', COALESCE(q->>'splitMethod', 'equal'),
            'payments', COALESCE(q->'payments', jsonb_build_array(jsonb_build_object('accountId',
            actor, 'amount', q->>'amount'))),
            'participants', COALESCE(q->'participants', jsonb_build_array(jsonb_build_object(
            'accountId', actor))),
            'remainderAssignee', q->>'remainderAssignee');
        IF EXISTS (SELECT FROM jsonb_array_elements((template_data->'payments') || (template_data->
            'participants')) p
            WHERE (p->>'accountId')::UUID IS DISTINCT FROM actor AND NOT EXISTS (
            SELECT FROM account_platform.couple_memberships a
            JOIN account_platform.couple_memberships member ON a.space_id = member.space_id
            JOIN account_platform.couple_spaces cs ON cs.id = a.space_id
            AND cs.state = 'active'
            WHERE a.account_id = actor AND member.account_id = (p->>'accountId')::UUID)) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF NOT isfinite((q->>'anchorDate')::DATE) OR
        (SELECT sum(budget_savings.amount(p->'amount', curr)) FROM jsonb_array_elements(
            template_data->'payments') p) IS DISTINCT FROM amt THEN
            RAISE EXCEPTION 'invalid template' USING ERRCODE = '22023';
        END IF;
        IF (budget_savings.compute_split(amt, curr, template_data->>'splitMethod', template_data->
            'participants',
            (template_data->>'remainderAssignee')::UUID)->>'needsRemainderChoice')::BOOLEAN THEN
            RAISE EXCEPTION 'invalid remainder' USING ERRCODE = '22023';
        END IF;
        IF op = 'recurring.edit' THEN
            UPDATE budget_savings.recurring_rules SET title = template_data->>'title', amount = amt,
                currency = curr,
                template = template_data, category_id = cat, split_method = template_data->>
                'splitMethod',
                timezone = ZONE, interval_count = COALESCE((q->>'intervalCount')::INTEGER,
                interval_count), updated_at = clock_timestamp()
            WHERE id = target_id AND status <> 'ended';
            IF NOT FOUND THEN
                RAISE EXCEPTION 'invalid state' USING ERRCODE = '22023';
            END IF;
            UPDATE account_platform.resources SET version = version+1
                WHERE id = target_id;
            RETURN target_id;
        END IF;
        target_id := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (target_id, 'M07', 'recurring', actor);
        INSERT INTO budget_savings.recurring_rules(
            id, title, amount, currency, category_id, cadence, interval_count, anchor_date,
            day_of_month, timezone, split_method, template
        ) VALUES (
            target_id, btrim(q->>'title'), amt, curr, NULLIF(q->>'categoryId', '')::UUID,
            q->>'cadence', COALESCE((q->>'intervalCount')::INTEGER, 1),
            (q->>'anchorDate')::DATE,
            COALESCE(NULLIF(q->>'dayOfMonth', '')::INTEGER, extract(day
            FROM (q->>'anchorDate')::DATE)::INTEGER),
            COALESCE(NULLIF(q->>'timezone', ''), 'Asia/Ho_Chi_Minh'),
            COALESCE(NULLIF(q->>'splitMethod', ''), 'equal'), template_data
        );
        RETURN target_id;
    ELSIF op IN ('recurring.pause', 'recurring.resume', 'recurring.end') THEN
        SELECT * INTO r FROM account_platform.resources WHERE id = target_id
            AND module = 'M07' AND kind = 'recurring' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR r.owner_id <> actor THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF NOT EXISTS (SELECT FROM budget_savings.recurring_rules WHERE id = target_id
            AND
            (status = 'active' AND op IN ('recurring.pause', 'recurring.end')
            OR status = 'paused' AND op IN ('recurring.resume', 'recurring.end'))) THEN
            RAISE EXCEPTION 'invalid recurring state' USING ERRCODE = '22023';
        END IF;
        UPDATE budget_savings.recurring_rules SET
        status = CASE op WHEN 'recurring.pause' THEN 'paused' WHEN 'recurring.resume' THEN 'active'
            ELSE 'ended' END,
            updated_at = clock_timestamp()
        WHERE id = target_id AND status <> 'ended';
        IF NOT FOUND THEN
            RAISE EXCEPTION 'rule ended' USING ERRCODE = '22023';
        END IF;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target_id;
        RETURN target_id;
    ELSIF op = 'recurring.generate' THEN
        SELECT * INTO r FROM account_platform.resources WHERE id = target_id
            AND module = 'M07' AND kind = 'recurring' AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR r.owner_id <> actor THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO STRICT rr FROM budget_savings.recurring_rules
            WHERE id = target_id FOR UPDATE;
        IF rr.status <> 'active' THEN
            RAISE EXCEPTION 'rule not active' USING ERRCODE = '22023';
        END IF;
        p_start := COALESCE((q->>'periodDate')::DATE,
            ((COALESCE((q->>'asOf')::TIMESTAMPTZ, clock_timestamp())) AT TIME ZONE rr.timezone)::DATE);
        due := budget_savings.next_due_date(rr, p_start);
        periods := CASE rr.cadence WHEN 'yearly' THEN extract(year
            FROM due)-extract(year FROM rr.anchor_date)
        WHEN 'monthly' THEN (extract(year FROM due)-extract(year FROM rr.anchor_date))*12
        +extract(month FROM due)-extract(month FROM rr.anchor_date)
        ELSE due-rr.anchor_date END;
        IF due < rr.anchor_date OR NOT isfinite(due) OR periods % (rr.interval_count * CASE
            WHEN rr.cadence = 'weekly' THEN 7 ELSE 1 END) <> 0 THEN
            RAISE EXCEPTION 'invalid occurrence' USING ERRCODE = '22023';
        END IF;
        p_key := CASE rr.cadence
        WHEN 'monthly' THEN to_char(due, 'YYYY-MM')
        WHEN 'yearly' THEN to_char(due, 'YYYY')
        ELSE to_char(due, 'YYYY-MM-DD')
        END;
        INSERT INTO budget_savings.recurring_candidates(rule_id, period_key, due_date, amount,
            currency, status, template)
        VALUES (rr.id, p_key, due, rr.amount, rr.currency, 'pending', rr.template)
        ON CONFLICT (rule_id, period_key) DO NOTHING
        RETURNING id INTO target_id;
        IF target_id IS NULL THEN
            SELECT id INTO target_id FROM budget_savings.recurring_candidates
                WHERE rule_id = rr.id AND period_key = p_key;
        END IF;
        RETURN target_id;
    ELSIF op IN ('recurring.confirm', 'recurring.skip') THEN
        SELECT * INTO cand FROM budget_savings.recurring_candidates
            WHERE id = target_id AND status = 'pending' FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'candidate unavailable' USING ERRCODE = '22023';
        END IF;
        SELECT * INTO r FROM account_platform.resources WHERE id = cand.rule_id
            AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND OR r.owner_id <> actor THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF op = 'recurring.skip' THEN
            UPDATE budget_savings.recurring_candidates SET status = 'skipped'
                WHERE id = cand.id;
            RETURN cand.id;
        END IF;
        exp_id := budget_savings.change_expense(h, actor, cmd, cand.template || jsonb_build_object(
            'op', 'expense.create', 'spentOn', cand.due_date, 'currency', cand.currency, 'amount',
            cand.amount::TEXT,
            'notes', 'Từ lịch định kỳ ' || cand.period_key));
        UPDATE budget_savings.recurring_candidates SET status = 'confirmed', expense_id = exp_id
            WHERE id = cand.id;
        RETURN exp_id;
    ELSIF op = 'fx.save' THEN
        IF (q->>'baseCurrency') IS NULL OR (q->>'quoteCurrency') IS NULL
            OR (q->>'baseCurrency') = (q->>'quoteCurrency') THEN
            RAISE EXCEPTION 'invalid currencies' USING ERRCODE = '22023';
        END IF;
        IF jsonb_typeof(q->'rate') IS DISTINCT FROM 'string' OR (q->>'rate') !~
            '^[0-9]+([.][0-9]+)?$' OR (q->>'rate')::NUMERIC <= 0 THEN
            RAISE EXCEPTION 'invalid fx rate' USING ERRCODE = '22023';
        END IF;
        fx_id := gen_random_uuid();
        INSERT INTO budget_savings.fx_snapshots(
            id, owner_id, base_currency, quote_currency, rate, effective_date, source_label, method,
            confirmed_by
        ) VALUES (
            fx_id, actor, q->>'baseCurrency', q->>'quoteCurrency', (q->>'rate')::NUMERIC,
            COALESCE((q->>'effectiveDate')::DATE, CURRENT_DATE),
            btrim(q->>'sourceLabel'), COALESCE(NULLIF(btrim(COALESCE(q->>'method', '')), ''),
            'manual'), actor
        );
        RETURN fx_id;
    ELSIF op = 'settlement.create_cross_currency' THEN
        IF NOT isfinite(COALESCE(NULLIF(q->>'fxEffectiveDate', '')::DATE, CURRENT_DATE))
            OR q->>'receivedCurrency' IS NOT NULL AND q->>'receivedCurrency' = q->>'currency'
            OR
        EXISTS (SELECT FROM jsonb_each(q) kv WHERE kv.key IN ('fxRate', 'fxRemainder', 'fxFee')
            AND kv.value <> '""'::JSONB AND (jsonb_typeof(kv.value) <> 'string'
            OR (kv.value #>> '{}') !~ '^[0-9]+([.][0-9]+)?$')) THEN
            RAISE EXCEPTION 'invalid conversion' USING ERRCODE = '22023';
        END IF;
        SELECT cs.id INTO sp_id FROM account_platform.couple_memberships am
        JOIN account_platform.couple_spaces cs ON cs.id = am.space_id
        JOIN account_platform.couple_memberships pm ON pm.space_id = cs.id
            AND pm.account_id = (q->>'receiverId')::UUID
        WHERE am.account_id = actor ORDER BY (cs.state = 'active') DESC, cs.created_at DESC LIMIT 1;
        IF sp_id IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        PERFORM budget_savings.check_space_policy(sp_id, FALSE);
        target_id := gen_random_uuid();
        INSERT INTO budget_savings.settlements(
            id, sender_id, receiver_id, amount, currency, settled_on, method, note, space_id, status,
            received_amount, received_currency, fx_rate, fx_fee, fx_remainder, fx_source,
            fx_effective_date
        ) VALUES (
            target_id, actor, (q->>'receiverId')::UUID,
            budget_savings.amount(q->'amount', q->>'currency'), q->>'currency',
            COALESCE((q->>'settledOn')::DATE, CURRENT_DATE), 'cross_currency', COALESCE(q->>'note',
            ''), sp_id, 'pending',
            CASE WHEN q ? 'receivedAmount' AND q->>'receivedAmount' <> '' THEN budget_savings.amount
            (q->'receivedAmount', q->>'receivedCurrency') END,
            NULLIF(q->>'receivedCurrency', ''),
            CASE WHEN q->'acceptFx' = 'true'::JSONB AND q ? 'fxRate'
            AND q->>'fxRate' <> '' THEN (q->>'fxRate')::NUMERIC END,
            CASE WHEN q ? 'fxFee' AND q->>'fxFee' <> '' THEN budget_savings.amount(q->'fxFee', q->>
            'receivedCurrency') END,
            CASE WHEN q ? 'fxRemainder' AND q->>'fxRemainder' <> '' THEN (q->>'fxRemainder')::NUMERIC
            END,
            NULLIF(btrim(COALESCE(q->>'fxSource', '')), ''),
            NULLIF(q->>'fxEffectiveDate', '')::DATE
        );
        RETURN target_id;
    END IF;
    RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END
$_$;

CREATE FUNCTION budget_savings.check_command_result(
    h TEXT,
    actor UUID,
    q JSONB,
    result_id UUID
)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    resource_id_to_check UUID := result_id;
    linked_space UUID;
    party UUID;
    template_data JSONB;
BEGIN
    IF op IN ('fund.create', 'expense.create', 'budget.create', 'budget.edit')
        AND NULLIF(q->>'spaceId', '') IS NOT NULL THEN
        IF app_internal.can_read_resource(h, (q->>'spaceId')::UUID) IS NOT TRUE THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT g.space_id INTO linked_space FROM account_platform.resource_grants g
        WHERE g.resource_id = (q->>'spaceId')::UUID AND g.revoked_at IS NULL;
        IF FOUND THEN
            PERFORM budget_savings.require_active_pair(linked_space);
        END IF;
    END IF;
    IF op LIKE 'settlement.%' THEN
        IF NOT EXISTS (SELECT FROM budget_savings.settlements s
            WHERE s.id = result_id AND budget_savings.settlement_visible(h, s)) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN;
    ELSIF op LIKE 'refund.%' OR op LIKE 'adjustment.%' THEN
        SELECT expense_id INTO resource_id_to_check FROM budget_savings.change_context
            WHERE change_id = result_id;
    ELSIF op IN ('recurring.confirm', 'recurring.skip', 'recurring.generate') THEN
        SELECT rule_id, template INTO resource_id_to_check, template_data
        FROM budget_savings.recurring_candidates
        WHERE id = CASE WHEN op = 'recurring.generate' THEN result_id
            ELSE (q->>'id')::UUID END;
        IF op = 'recurring.confirm' AND app_internal.can_read_resource(h, result_id) IS NOT TRUE
            THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    ELSIF op IN ('recurring.create', 'recurring.edit') THEN
        SELECT template INTO template_data FROM budget_savings.recurring_rules
            WHERE id = result_id;
    ELSIF op LIKE 'category.%' OR op = 'fx.save' THEN
        RETURN;
    END IF;
    IF app_internal.can_read_resource(h, resource_id_to_check) IS NOT TRUE THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT g.space_id INTO linked_space FROM account_platform.resource_grants g
    WHERE g.resource_id = resource_id_to_check AND g.revoked_at IS NULL;
    IF FOUND THEN
        PERFORM budget_savings.require_active_pair(linked_space);
    END IF;
    IF template_data IS NOT NULL AND op <> 'recurring.skip' THEN
        FOR party IN SELECT DISTINCT (x->>'accountId')::UUID
        FROM jsonb_array_elements((template_data->'participants') || (template_data->'payments')) x
        WHERE (x->>'accountId')::UUID IS DISTINCT FROM actor
        LOOP
            SELECT m.space_id INTO linked_space FROM account_platform.couple_memberships m
            JOIN account_platform.couple_memberships p ON p.space_id = m.space_id
                AND p.account_id = party
            JOIN account_platform.couple_spaces cs ON cs.id = m.space_id
                AND cs.state = 'active'
            WHERE m.account_id = actor;
            PERFORM budget_savings.require_active_pair(linked_space);
        END LOOP;
    END IF;
END
$$;

CREATE FUNCTION budget_savings.check_fx_confirmation(h TEXT, actor UUID, q JSONB)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    s budget_savings.settlements;
    outstanding NUMERIC;
BEGIN
    SELECT * INTO s FROM budget_savings.settlements WHERE id = (q->>'id')::UUID
        AND receiver_id = actor AND method = 'cross_currency' FOR UPDATE;
    IF NOT FOUND THEN
        RETURN;
    END IF;
    PERFORM 1 FROM account_platform.couple_spaces WHERE id = s.space_id
        AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF q->'acceptFx' IS DISTINCT FROM 'true'::JSONB OR s.fx_rate IS NULL
        OR
    s.received_currency IS NULL OR s.currency = s.received_currency
        OR s.received_amount IS NULL OR
    s.fx_fee IS NULL OR s.fx_remainder IS DISTINCT FROM 0 OR s.fx_source IS NULL
        OR s.fx_effective_date IS NULL OR
    s.amount*s.fx_rate IS DISTINCT FROM s.received_amount+s.fx_fee THEN
        RAISE EXCEPTION 'invalid or incomplete conversion' USING ERRCODE = '22023';
    END IF;
    SELECT (entry->>'net')::NUMERIC INTO outstanding
    FROM jsonb_array_elements(budget_savings.compute_balances(h)) entry
    WHERE entry->>'currency' = s.currency;
    IF outstanding IS NULL OR outstanding < s.amount THEN
        RAISE EXCEPTION 'invalid outstanding' USING ERRCODE = '22023';
    END IF;
END
$$;

CREATE FUNCTION budget_savings.compute_split(
    p_total NUMERIC,
    p_currency TEXT,
    p_method TEXT,
    p_participants JSONB,
    p_remainder_assignee UUID DEFAULT NULL::UUID
)
RETURNS JSONB
LANGUAGE plpgsql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    scale INTEGER := budget_savings.currency_scale(p_currency);
    factor NUMERIC := power(10::NUMERIC, scale);
    total_minor NUMERIC := round(p_total * factor);
    n INTEGER;
    item JSONB;
    acct UUID;
    val NUMERIC;
    sum_val NUMERIC := 0;
    base_sum NUMERIC := 0;
    remainder NUMERIC := 0;
    raw_shares JSONB := '[]'::JSONB;
    final_shares JSONB := '[]'::JSONB;
    share_minor NUMERIC;
    assigned_found BOOLEAN := FALSE;
    idx INTEGER := 0;
    seen_ids UUID[] := ARRAY[]::UUID[];
BEGIN
    IF p_total IS NULL OR p_total <= 0 OR p_total * factor <> trunc(p_total * factor) THEN
        RAISE EXCEPTION 'invalid split total' USING ERRCODE = '22023';
    END IF;
    IF p_method NOT IN ('equal', 'fixed', 'percentage', 'weighted') THEN
        RAISE EXCEPTION 'invalid split method' USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(p_participants) IS DISTINCT FROM 'array' OR jsonb_array_length(p_participants) =
        0 THEN
        RAISE EXCEPTION 'invalid participants' USING ERRCODE = '22023';
    END IF;
    n := jsonb_array_length(p_participants);

    FOR item IN SELECT * FROM jsonb_array_elements(p_participants) LOOP
        acct := (item->>'accountId')::UUID;
        IF acct IS NULL OR acct = ANY(seen_ids) THEN
            RAISE EXCEPTION 'duplicate or invalid participant' USING ERRCODE = '22023';
        END IF;
        seen_ids := array_append(seen_ids, acct);
        IF p_method = 'fixed' THEN
            val := budget_savings.amount(item->'value', p_currency);
            IF val <= 0 THEN
                RAISE EXCEPTION 'invalid fixed share' USING ERRCODE = '22023';
            END IF;
            sum_val := sum_val + round(val * factor);
            raw_shares := raw_shares || jsonb_build_object('accountId', acct, 'minor', round(val *
                factor));
        ELSIF p_method = 'percentage' THEN
            IF jsonb_typeof(item->'value') IS DISTINCT FROM 'string'
                OR (item->>'value') !~ '^[0-9]{1,3}([.][0-9]{1,4})?$' THEN
                RAISE EXCEPTION 'invalid percentage' USING ERRCODE = '22023';
            END IF;
            val := (item->>'value')::NUMERIC;
            IF val <= 0 THEN
                RAISE EXCEPTION 'invalid percentage' USING ERRCODE = '22023';
            END IF;
            sum_val := sum_val + val;
            raw_shares := raw_shares || jsonb_build_object('accountId', acct, 'weight', val);
        ELSIF p_method = 'weighted' THEN
            IF jsonb_typeof(item->'value') IS DISTINCT FROM 'string'
                OR (item->>'value') !~ '^[0-9]{1,8}([.][0-9]{1,4})?$' THEN
                RAISE EXCEPTION 'invalid weight' USING ERRCODE = '22023';
            END IF;
            val := (item->>'value')::NUMERIC;
            IF val <= 0 THEN
                RAISE EXCEPTION 'invalid weight' USING ERRCODE = '22023';
            END IF;
            sum_val := sum_val + val;
            raw_shares := raw_shares || jsonb_build_object('accountId', acct, 'weight', val);
        ELSE
            sum_val := sum_val + 1;
            raw_shares := raw_shares || jsonb_build_object('accountId', acct, 'weight', 1);
        END IF;
    END LOOP;

    IF p_method = 'fixed' THEN
        IF sum_val <> total_minor THEN
            RAISE EXCEPTION 'allocation mismatch' USING ERRCODE = '22023';
        END IF;
        FOR item IN SELECT * FROM jsonb_array_elements(raw_shares) LOOP
            share_minor := (item->>'minor')::NUMERIC;
            final_shares := final_shares || jsonb_build_object(
                'accountId', item->>'accountId',
                'amount', round(share_minor / factor, scale)::TEXT
            );
        END LOOP;
        RETURN jsonb_build_object(
            'method', p_method, 'currency', p_currency, 'total', round(p_total, scale)::TEXT,
            'remainder', '0', 'needsRemainderChoice', FALSE, 'shares', final_shares
        );
    END IF;

    IF p_method = 'percentage' AND sum_val <> 100 THEN
        RAISE EXCEPTION 'percentage must equal 100' USING ERRCODE = '22023';
    END IF;
    IF sum_val <= 0 THEN
        RAISE EXCEPTION 'invalid split weights' USING ERRCODE = '22023';
    END IF;

    FOR item IN SELECT * FROM jsonb_array_elements(raw_shares) LOOP
        share_minor := floor((total_minor * (item->>'weight')::NUMERIC) / sum_val);
        base_sum := base_sum + share_minor;
        final_shares := final_shares || jsonb_build_object(
            'accountId', item->>'accountId',
            'minor', share_minor
        );
    END LOOP;

    remainder := total_minor - base_sum;
    IF remainder > 0 THEN
        IF p_remainder_assignee IS NOT NULL THEN
            IF NOT (p_remainder_assignee = ANY(seen_ids)) THEN
                RAISE EXCEPTION 'invalid remainder assignee' USING ERRCODE = '22023';
            END IF;
            raw_shares := '[]'::JSONB;
            FOR item IN SELECT * FROM jsonb_array_elements(final_shares) LOOP
                acct := (item->>'accountId')::UUID;
                share_minor := (item->>'minor')::NUMERIC;
                IF acct = p_remainder_assignee AND NOT assigned_found THEN
                    share_minor := share_minor + remainder;
                    assigned_found := TRUE;
                END IF;
                raw_shares := raw_shares || jsonb_build_object(
                    'accountId', acct,
                    'amount', round(share_minor / factor, scale)::TEXT
                );
            END LOOP;
            RETURN jsonb_build_object(
                'method', p_method, 'currency', p_currency, 'total', round(p_total, scale)::TEXT,
                'remainder', round(remainder / factor, scale)::TEXT, 'remainderAssignee',
                p_remainder_assignee,
                'needsRemainderChoice', FALSE, 'shares', raw_shares
            );
        END IF;
        -- OP-04: Never auto-assign remainder silently; expose preview for explicit choice.
        raw_shares := '[]'::JSONB;
        FOR item IN SELECT * FROM jsonb_array_elements(final_shares) LOOP
            raw_shares := raw_shares || jsonb_build_object(
                'accountId', item->>'accountId',
                'amount', round(((item->>'minor')::NUMERIC) / factor, scale)::TEXT
            );
        END LOOP;
        RETURN jsonb_build_object(
            'method', p_method, 'currency', p_currency, 'total', round(p_total, scale)::TEXT,
            'remainder', round(remainder / factor, scale)::TEXT,
            'needsRemainderChoice', TRUE, 'shares', raw_shares
        );
    END IF;

    raw_shares := '[]'::JSONB;
    FOR item IN SELECT * FROM jsonb_array_elements(final_shares) LOOP
        raw_shares := raw_shares || jsonb_build_object(
            'accountId', item->>'accountId',
            'amount', round(((item->>'minor')::NUMERIC) / factor, scale)::TEXT
        );
    END LOOP;
    RETURN jsonb_build_object(
        'method', p_method, 'currency', p_currency, 'total', round(p_total, scale)::TEXT,
        'remainder', '0', 'needsRemainderChoice', FALSE, 'shares', raw_shares
    );
END
$_$;

CREATE FUNCTION budget_savings.debt_visible(h TEXT, expense UUID, pair_id UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT app_internal.can_read_resource(h, expense) AND EXISTS (
        SELECT FROM budget_savings.expenses e
        JOIN account_platform.resource_grants g ON g.resource_id = e.id
        AND g.revoked_at IS NULL
        WHERE e.id = expense AND e.status = 'confirmed' AND g.space_id = pair_id
        AND budget_savings.reconciliation_open(pair_id, e.confirmed_at))
$$;

CREATE FUNCTION budget_savings.summary(f budget_savings.funds)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'fundId', f.id,
        'target', f.target::TEXT,
        'currency', f.currency,
        'balance', b.total::TEXT,
        'updatedAt', f.updated_at,
        'state', CASE WHEN f.state = 'active' AND b.total >= f.target THEN 'reached'
        ELSE f.state END
    )
    FROM (
        SELECT f.opening + COALESCE(sum(amount), 0) AS total
        FROM budget_savings.movements
        WHERE fund_id = f.id AND decision = 'confirmed' AND kind <> 'target'
    ) b
$$;
