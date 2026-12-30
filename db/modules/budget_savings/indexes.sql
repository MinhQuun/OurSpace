-- Budget Savings / Indexes

CREATE UNIQUE INDEX categories_builtin_label ON budget_savings.categories
    USING btree (lower(btrim(label))) WHERE is_builtin;

CREATE UNIQUE INDEX categories_owner_label ON budget_savings.categories
    USING btree (owner_id, lower(btrim(label))) WHERE (NOT is_builtin);

CREATE INDEX expense_adjustments_by_expense ON budget_savings.expense_adjustments
    USING btree (expense_id, status);

CREATE INDEX expense_approvals_by_expense ON budget_savings.expense_approvals
    USING btree (expense_id, expense_version);

CREATE INDEX expense_refunds_by_expense ON budget_savings.expense_refunds
    USING btree (expense_id, status);

CREATE INDEX fx_snapshots_pair_date ON budget_savings.fx_snapshots
    USING btree (base_currency, quote_currency, effective_date DESC);

CREATE INDEX money_history_by_resource ON budget_savings.history USING btree (resource_id,
    recorded_at);

CREATE INDEX movements_by_fund ON budget_savings.movements USING btree (fund_id, created_at);

CREATE UNIQUE INDEX movements_single_reversal ON budget_savings.movements
    USING btree (reverses_movement_id) WHERE ((reverses_movement_id IS NOT NULL)
    AND (decision = ANY (ARRAY['pending'::TEXT, 'confirmed'::TEXT])));

CREATE INDEX settlements_by_expense ON budget_savings.settlements USING btree (expense_id);

CREATE INDEX settlements_by_parties ON budget_savings.settlements USING btree (sender_id,
    receiver_id, currency, status);
