-- REV-0115 / DEC-03 / M07 D24:
-- Cross-currency settlements (and other settlements without expense_id) passed NULL as the
-- confirmed cutoff to budget_savings.reconciliation_open(). While a Couple Space is
-- disconnecting/frozen inside the 30-day window, `d.initiated_at > NULL` evaluated to FALSE,
-- hiding pre-disconnect confirmed FX settlements, resurrecting paid balances, and breaking
-- idempotent replay. Compare against COALESCE(s.decided_at, s.created_at) so only settlements
-- decided/created before Disconnect remain visible inside the 30-day window.
-- Active Spaces stay open; post-30-day, closed Spaces, and deleted accounts stay fail-closed.
CREATE OR REPLACE FUNCTION budget_savings.settlement_visible(h TEXT, s budget_savings.settlements)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT app_internal.session_actor(h) IN (s.sender_id, s.receiver_id)
        AND CASE WHEN s.expense_id IS NULL THEN
            budget_savings.reconciliation_open(s.space_id, COALESCE(s.decided_at, s.created_at))
        ELSE budget_savings.debt_visible(h, s.expense_id, s.space_id) END
$$;
