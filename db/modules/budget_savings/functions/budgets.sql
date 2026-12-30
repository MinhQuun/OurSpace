-- Budget Savings / Budgets

CREATE FUNCTION budget_savings.budget_usage(h TEXT, b budget_savings.budgets)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    scale INTEGER := budget_savings.currency_scale(b.currency);
    actual_net NUMERIC := 0;
    pending_total NUMERIC := 0;
    matched_count INTEGER := 0;
    pct NUMERIC := 0;
    alert_state TEXT := 'ok';
    th INTEGER;
    shared_space UUID;
    pending_ids JSONB;
    matched_ids JSONB := '[]'::JSONB;
BEGIN
    IF b.trip_id IS NOT NULL AND app_internal.can_read_resource(h, b.trip_id) IS NOT TRUE THEN
        RETURN NULL;
    END IF;
    -- An explicit budget grant narrows both views to expenses shared in this couple.
    SELECT g.space_id INTO shared_space FROM account_platform.resource_grants g
    JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
    WHERE g.resource_id = b.id AND g.revoked_at IS NULL;
    WITH eligible AS (
        SELECT DISTINCT e.id, e.amount, e.status
        FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id = e.id
        WHERE r.deleted_at IS NULL
        AND e.currency = b.currency
        AND e.spent_on BETWEEN b.period_start AND b.period_end
        AND e.status IN ('confirmed', 'pending')
        AND app_internal.can_read_resource(h, e.id)
        AND (shared_space IS NULL OR EXISTS (
        SELECT FROM account_platform.resource_grants eg
        WHERE eg.resource_id = e.id AND eg.space_id = shared_space
        AND eg.revoked_at IS NULL
    ))
        AND (b.space_id IS NULL OR e.space_id = b.space_id)
        AND (b.category_id IS NULL OR e.category_id = b.category_id)
        AND (b.trip_id IS NULL OR EXISTS (
        SELECT 1 FROM budget_savings.expense_sources es
        WHERE es.expense_id = e.id
        AND es.source_id IN (SELECT travel_planner.expense_targets(h, b.trip_id))
    ))
    )
    SELECT
    COALESCE(sum(CASE WHEN status = 'confirmed' THEN budget_savings.expense_net_amount(id)
        ELSE 0 END), 0),
        COALESCE(sum(CASE WHEN status = 'pending' THEN amount ELSE 0 END), 0),
        count(*) FILTER (WHERE status = 'confirmed')::INTEGER,
        COALESCE(jsonb_agg(id ORDER BY id) FILTER (WHERE status = 'confirmed'), '[]'::JSONB),
        COALESCE(jsonb_agg(id ORDER BY id) FILTER (WHERE status = 'pending'), '[]'::JSONB)
    INTO actual_net, pending_total, matched_count, matched_ids, pending_ids
    FROM eligible;

    IF b.limit_amount > 0 THEN
        pct := round((actual_net * 100) / b.limit_amount, 2);
    END IF;
    IF actual_net > b.limit_amount THEN
        alert_state := 'over_100';
    ELSIF actual_net = b.limit_amount THEN
        alert_state := 'at_100';
    ELSE
        FOREACH th IN ARRAY b.alert_thresholds LOOP
            IF actual_net * 100 >= th * b.limit_amount THEN
                alert_state := 'warning_' || th::TEXT;
            END IF;
        END LOOP;
    END IF;

    RETURN jsonb_build_object(
        'id', b.id, 'version', (SELECT version FROM account_platform.resources
        WHERE id = b.id),
        'owner', (SELECT owner_id = app_internal.session_actor(h) FROM account_platform.resources
        WHERE id = b.id),
        'title', b.title, 'scope', b.scope, 'currency', b.currency,
        'limitAmount', round(b.limit_amount, scale)::TEXT,
        'actualNet', round(actual_net, scale)::TEXT,
        'remaining', round(b.limit_amount - actual_net, scale)::TEXT,
        'pendingAmount', round(pending_total, scale)::TEXT,
        'usagePercent', pct::TEXT,
        'alertState', alert_state,
        'alertThresholds', to_jsonb(b.alert_thresholds),
        'expenseCount', matched_count,
        'expenseIds', matched_ids, 'pendingIds', pending_ids, 'shared', shared_space IS NOT NULL,
        'periodStart', b.period_start, 'periodEnd', b.period_end, 'timezone', b.timezone,
        'categoryId', b.category_id, 'tripId', b.trip_id, 'spaceId', b.space_id,
        'status', b.status, 'closedSnapshot', CASE WHEN b.closed_snapshot IS NOT NULL
        AND EXISTS (SELECT FROM account_platform.resources WHERE id = b.id
        AND owner_id = app_internal.session_actor(h))
        AND (b.closed_snapshot ? 'pendingIds' OR (b.closed_snapshot->>'pendingAmount')::NUMERIC = 0)
        AND NOT EXISTS (SELECT FROM jsonb_array_elements_text(
        (b.closed_snapshot->'expenseIds') || COALESCE(b.closed_snapshot->'pendingIds', '[]'::JSONB))
        e
        WHERE app_internal.can_read_resource(h, e::UUID) IS NOT TRUE)
        THEN b.closed_snapshot END, 'closedAt', b.closed_at,
        'rolloverEnabled', FALSE
    );
END
$$;

CREATE FUNCTION budget_savings.change_category(actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    item UUID;
    pair_id UUID;
    op TEXT := q->>'op';
    cat_id UUID := (q->>'id')::UUID;
    target_id UUID := (q->>'targetId')::UUID;
    p_label TEXT := btrim(COALESCE(q->>'label', ''));
BEGIN
    IF op = 'category.create' THEN
        IF p_label = '' OR length(p_label) > 80 THEN
            RAISE EXCEPTION 'invalid label' USING ERRCODE = '22023';
        END IF;
        INSERT INTO budget_savings.categories(owner_id, label, is_builtin)
            VALUES (actor, p_label, FALSE)
        RETURNING id INTO cat_id;
        RETURN cat_id;
    ELSIF op = 'category.rename' THEN
        IF p_label = '' OR length(p_label) > 80 THEN
            RAISE EXCEPTION 'invalid label' USING ERRCODE = '22023';
        END IF;
        UPDATE budget_savings.categories SET label = p_label, updated_at = clock_timestamp()
        WHERE id = cat_id AND owner_id = actor AND NOT is_builtin;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN cat_id;
    ELSIF op = 'category.archive' THEN
        UPDATE budget_savings.categories SET is_archived = TRUE, updated_at = clock_timestamp()
        WHERE id = cat_id AND owner_id = actor AND NOT is_builtin;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN cat_id;
    ELSIF op = 'category.remap' THEN
        IF NOT EXISTS (SELECT 1 FROM budget_savings.categories WHERE id = cat_id
            AND owner_id = actor AND NOT is_builtin)
            OR NOT EXISTS (SELECT 1 FROM budget_savings.categories
            WHERE id = target_id AND (is_builtin OR owner_id = actor)
            AND NOT is_archived) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        -- Category ownership alone cannot authorize rewriting a closed shared record.
        FOR item IN
        SELECT e.id FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id = e.id
        WHERE r.owner_id = actor AND r.deleted_at IS NULL AND r.access_mode = 'standard'
            AND e.category_id = cat_id
        ORDER BY e.id FOR UPDATE OF r
        LOOP
            SELECT g.space_id INTO pair_id FROM account_platform.resource_grants g
            WHERE g.resource_id = item AND g.revoked_at IS NULL;
            IF FOUND THEN
                IF NOT EXISTS (SELECT FROM account_platform.couple_spaces cs
                    WHERE cs.id = pair_id
                    AND cs.state = 'active' AND budget_savings.members_active(cs.id)) THEN
                    CONTINUE;
                END IF;
                PERFORM budget_savings.require_active_pair(pair_id);
            END IF;
            UPDATE budget_savings.expenses SET category_id = target_id, updated_at = clock_timestamp
                ()
            WHERE id = item AND category_id = cat_id;
        END LOOP;
        RETURN cat_id;
    END IF;
    RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION budget_savings.currency_scale(currency TEXT)
RETURNS INTEGER
LANGUAGE sql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE WHEN currency IN ('VND', 'JPY') THEN 0 ELSE 2 END
$$;

CREATE FUNCTION budget_savings.multi_currency_summary(
    h TEXT,
    p_target_currency TEXT DEFAULT NULL::TEXT
)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    rec record;
    originals JSONB := '[]'::JSONB;
    missing JSONB := '[]'::JSONB;
    residues JSONB := '[]'::JSONB;
    conversions JSONB := '[]'::JSONB;
    converted NUMERIC;
    converted_total NUMERIC := 0;
    has_target BOOLEAN := NULLIF(p_target_currency, '') IS NOT NULL;
    fx_row budget_savings.fx_snapshots;
    scale INTEGER;
    target_scale INTEGER;
BEGIN
    IF has_target THEN
        target_scale := budget_savings.currency_scale(p_target_currency);
    END IF;
    FOR rec IN
    SELECT e.currency, sum(budget_savings.expense_net_amount(e.id)) AS total, count(*)::INTEGER AS
        cnt
    FROM budget_savings.expenses e
    JOIN account_platform.resources r ON r.id = e.id
    WHERE r.deleted_at IS NULL AND e.status = 'confirmed' AND app_internal.can_read_resource(h, e.id)
    GROUP BY e.currency ORDER BY e.currency
    LOOP
        scale := budget_savings.currency_scale(rec.currency);
        originals := originals || jsonb_build_object(
            'currency', rec.currency,
            'total', round(rec.total, scale)::TEXT,
            'expenseCount', rec.cnt
        );
        IF has_target THEN
            IF rec.currency = p_target_currency THEN
                converted_total := converted_total + rec.total;
            ELSE
                SELECT * INTO fx_row FROM budget_savings.fx_snapshots
                WHERE base_currency = rec.currency AND quote_currency = p_target_currency
                    AND effective_date <= CURRENT_DATE AND owner_id = actor
                ORDER BY effective_date DESC, confirmed_at DESC LIMIT 1;
                IF NOT FOUND THEN
                    missing := missing || to_jsonb(rec.currency);
                ELSE
                    converted := rec.total * fx_row.rate;
                    conversions := conversions || jsonb_build_object('currency', rec.currency,
                        'snapshot', fx_row.id,
                        'exact', trim_scale(converted)::TEXT, 'rate', fx_row.rate::TEXT, 'date',
                        fx_row.effective_date);
                    IF converted <> trunc(converted, target_scale) THEN
                        -- OP-04: expose the exact result and block implicit rounding.
                        residues := residues || jsonb_build_object('currency', rec.currency,
                            'remainder', trim_scale(converted-trunc(converted, target_scale))::TEXT);
                    ELSE
                        converted_total := converted_total + converted;
                    END IF;
                END IF;
            END IF;
        END IF;
    END LOOP;
    RETURN jsonb_build_object(
        'originals', originals, 'conversions', conversions, 'residues', residues,
        'targetCurrency', NULLIF(p_target_currency, ''),
        'convertedTotal', CASE WHEN has_target AND missing = '[]'::JSONB
        AND residues = '[]'::JSONB THEN round(converted_total, target_scale)::TEXT END,
        'convertedPartialTotal', CASE WHEN has_target AND (missing <> '[]'::JSONB
        OR residues <> '[]'::JSONB) THEN round(converted_total, target_scale)::TEXT END,
        'missingCurrencies', missing,
        'fxIncomplete', has_target AND (missing <> '[]'::JSONB OR residues <> '[]'::JSONB),
        'noCrossCurrencySum', NOT has_target
    );
END
$$;

CREATE FUNCTION budget_savings.next_due_date(
    rule budget_savings.recurring_rules,
    p_period_date DATE
)
RETURNS DATE
LANGUAGE sql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE
    WHEN rule.cadence = 'monthly' AND rule.day_of_month IS NOT NULL THEN
    make_date(
        extract(year FROM p_period_date)::INTEGER,
        extract(month FROM p_period_date)::INTEGER,
        LEAST(
        rule.day_of_month,
        extract(day FROM (date_trunc('month', p_period_date) + INTERVAL '1 month - 1 day'))::INTEGER
    )
    )
    WHEN rule.cadence = 'yearly' AND rule.day_of_month IS NOT NULL THEN
    make_date(
        extract(year FROM p_period_date)::INTEGER,
        extract(month FROM rule.anchor_date)::INTEGER,
        LEAST(
        rule.day_of_month,
        extract(day FROM (date_trunc('month', make_date(extract(year
        FROM p_period_date)::INTEGER, extract(month FROM rule.anchor_date)::INTEGER, 1)) + INTERVAL
        '1 month - 1 day'))::INTEGER
    )
    )
    ELSE p_period_date
    END
$$;
