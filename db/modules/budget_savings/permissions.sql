-- Budget Savings / Permissions

ALTER TABLE ONLY budget_savings.budgets FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.expenses FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.funds FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.recurring_rules FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.settlements FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.spaces FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.categories FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.change_context FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.expense_adjustments FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.expense_allocations FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.expense_approvals FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.expense_payments FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.expense_refunds FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.expense_revisions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.expense_sources FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.export_permissions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.export_requests FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.fund_links FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.fx_snapshots FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.history FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.movements FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.obligation_approvals FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY budget_savings.recurring_candidates FORCE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.budgets ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.categories ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.change_context ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.expense_adjustments ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.expense_allocations ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.expense_approvals ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.expense_payments ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.expense_refunds ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.expense_revisions ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.expense_sources ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.expenses ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.export_permissions ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.export_requests ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.fund_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.funds ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.fx_snapshots ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.history ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.movements ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.obligation_approvals ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.recurring_candidates ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.recurring_rules ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.settlements ENABLE ROW LEVEL SECURITY;

ALTER TABLE budget_savings.spaces ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.apply_money_trash_transition()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_budget_savings(h TEXT, q JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_budget_savings(h TEXT, q JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_budget_savings_0358(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_budget_savings_0359(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_budget_savings_0360(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_budget_savings_0361(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_budget_savings_0362(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_budget_savings_0363(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_budget_savings(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.write_budget_savings(h TEXT, cmd UUID, q JSONB) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.write_budget_savings_0358(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_budget_savings_0359(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_budget_savings_0360(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_budget_savings_0361(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.amount(raw JSONB, currency TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.budget_usage(h TEXT, b budget_savings.budgets)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_category(actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_expense(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_expense_0359(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_expense_0363(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_fund(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_fund_0358(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_planning(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_refund_or_adjust(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_refund_or_adjust_0360(h TEXT, actor UUID, cmd UUID, q
    JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_settlement(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_settlement_0360(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_settlement_0363(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.change_space(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.check_command_result(h TEXT, actor UUID, q JSONB, result_id
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.check_fx_confirmation(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.check_space_policy(p_space_id UUID, p_allow_legacy BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.compute_balances(h TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.compute_balances_for_space(h TEXT, p_space_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.compute_split(p_total NUMERIC, p_currency TEXT, p_method TEXT,
    p_participants JSONB, p_remainder_assignee UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.create_personal_visit_expense(h TEXT, visit UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.currency_scale(currency TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.debt_visible(h TEXT, expense UUID, pair_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.expense_details(h TEXT, e budget_savings.expenses)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.expense_details_0361(h TEXT, e budget_savings.expenses)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.expense_net_amount(p_expense_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.expense_position(expense UUID, person UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.expense_refund_status(p_expense_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.expense_remaining(expense UUID, person UUID, pair_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.export_rows(h TEXT, requested TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.fund_details(h TEXT, f budget_savings.funds)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.link_visit_expense(h TEXT, visit UUID, expense UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.members_active(pair_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.multi_currency_summary(h TEXT, p_target_currency TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.next_due_date(rule budget_savings.recurring_rules,
    p_period_date DATE) FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.reconciliation_open(pair_id UUID, confirmed TIMESTAMP WITH
    TIME ZONE) FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.require_active_pair(pair_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.settlement_visible(h TEXT, s budget_savings.settlements)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.shared_export_allowed(actor UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.space_details(h TEXT, s budget_savings.spaces)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.summary(f budget_savings.funds)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.sync_expense_parties(p_expense_id UUID, p_owner_id UUID,
    p_amount NUMERIC, p_currency TEXT, p_payments JSONB, p_split_method TEXT, p_participants JSONB,
    p_remainder_assignee UUID, p_draft BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION budget_savings.trip_expense(h TEXT, trip UUID, q JSONB)
    FROM PUBLIC;
