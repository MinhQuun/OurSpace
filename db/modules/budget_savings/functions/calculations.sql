-- Budget Savings / Calculations

CREATE FUNCTION budget_savings.amount(raw JSONB, currency TEXT)
RETURNS NUMERIC
LANGUAGE plpgsql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
BEGIN
    IF currency IS NULL OR currency !~ '^[A-Z]{3}$' OR
    jsonb_typeof(raw) IS DISTINCT FROM 'string' OR
    (raw #>> '{}') !~ '^-?[0-9]{1,16}([.][0-9]{1,2})?$' OR
    (currency IN ('VND', 'JPY') AND (raw #>> '{}')::NUMERIC <> trunc((raw #>> '{}')::NUMERIC)) THEN
        RAISE EXCEPTION 'invalid amount' USING ERRCODE = '22023';
    END IF;
    RETURN (raw #>> '{}')::NUMERIC;
END
$_$;

CREATE FUNCTION budget_savings.expense_net_amount(p_expense_id UUID)
RETURNS NUMERIC
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.amount
    + COALESCE((SELECT sum(a.delta_amount) FROM budget_savings.expense_adjustments a
        WHERE a.expense_id = e.id AND a.status = 'confirmed'), 0)
    - COALESCE((SELECT sum(r.amount) FROM budget_savings.expense_refunds r
        WHERE r.expense_id = e.id AND r.status = 'confirmed'), 0)
    FROM budget_savings.expenses e WHERE e.id = p_expense_id
$$;

CREATE FUNCTION budget_savings.members_active(pair_id UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT count(*) = 2 FROM account_platform.couple_memberships m
    JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
    WHERE m.space_id = pair_id
$$;

CREATE FUNCTION budget_savings.require_active_pair(pair_id UUID)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    live_members INTEGER;
BEGIN
    PERFORM a.id FROM account_platform.couple_spaces cs
    JOIN account_platform.couple_memberships m ON m.space_id = cs.id
    JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
    WHERE cs.id = pair_id AND cs.state = 'active' ORDER BY a.id FOR SHARE OF cs, a;
    GET DIAGNOSTICS live_members = ROW_COUNT;
    IF live_members <> 2 THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
END
$$;

CREATE FUNCTION budget_savings.reconciliation_open(
    pair_id UUID,
    confirmed TIMESTAMP WITH TIME ZONE
)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (SELECT FROM account_platform.couple_spaces cs WHERE cs.id = pair_id
        AND
        budget_savings.members_active(pair_id) AND
        (cs.state = 'active' OR (cs.state IN ('disconnecting', 'frozen')
        AND EXISTS (
        SELECT FROM account_platform.space_disconnects d WHERE d.space_id = pair_id
        AND d.initiated_at > confirmed AND d.processing_until > statement_timestamp()
        AND d.initiated_at+INTERVAL '30 days' > statement_timestamp()))))
$$;
