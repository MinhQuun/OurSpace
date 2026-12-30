-- Budget Savings / Foreign Keys

ALTER TABLE ONLY budget_savings.budgets
    ADD CONSTRAINT budgets_category_id_fkey FOREIGN KEY (category_id)
        REFERENCES budget_savings.categories(id);

ALTER TABLE ONLY budget_savings.budgets
    ADD CONSTRAINT budgets_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY budget_savings.budgets
    ADD CONSTRAINT budgets_space_id_fkey FOREIGN KEY (space_id) REFERENCES budget_savings.spaces(id);

ALTER TABLE ONLY budget_savings.budgets
    ADD CONSTRAINT budgets_trip_id_fkey FOREIGN KEY (trip_id) REFERENCES account_platform.resources(
        id);

ALTER TABLE ONLY budget_savings.categories
    ADD CONSTRAINT categories_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.categories
    ADD CONSTRAINT categories_parent_id_fkey FOREIGN KEY (parent_id)
        REFERENCES budget_savings.categories(id);

ALTER TABLE ONLY budget_savings.change_context
    ADD CONSTRAINT change_context_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.change_context
    ADD CONSTRAINT change_context_grant_id_fkey FOREIGN KEY (grant_id)
        REFERENCES account_platform.resource_grants(id);

ALTER TABLE ONLY budget_savings.change_context
    ADD CONSTRAINT change_context_paid_by_fkey FOREIGN KEY (paid_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.expense_adjustments
    ADD CONSTRAINT expense_adjustments_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.expense_adjustments
    ADD CONSTRAINT expense_adjustments_requested_by_fkey FOREIGN KEY (requested_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.expense_allocations
    ADD CONSTRAINT expense_allocations_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.expense_allocations
    ADD CONSTRAINT expense_allocations_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.expense_approvals
    ADD CONSTRAINT expense_approvals_beneficiary_id_fkey FOREIGN KEY (beneficiary_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.expense_approvals
    ADD CONSTRAINT expense_approvals_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.expense_approvals
    ADD CONSTRAINT expense_approvals_grant_id_fkey FOREIGN KEY (grant_id)
        REFERENCES account_platform.resource_grants(id);

ALTER TABLE ONLY budget_savings.expense_payments
    ADD CONSTRAINT expense_payments_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.expense_payments
    ADD CONSTRAINT expense_payments_payer_id_fkey FOREIGN KEY (payer_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.expense_refunds
    ADD CONSTRAINT expense_refunds_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.expense_refunds
    ADD CONSTRAINT expense_refunds_refunded_to_fkey FOREIGN KEY (refunded_to)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.expense_refunds
    ADD CONSTRAINT expense_refunds_requested_by_fkey FOREIGN KEY (requested_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.expense_revisions
    ADD CONSTRAINT expense_revisions_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.expense_revisions
    ADD CONSTRAINT expense_revisions_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.expense_sources
    ADD CONSTRAINT expense_sources_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.expense_sources
    ADD CONSTRAINT expense_sources_linked_by_fkey FOREIGN KEY (linked_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.expense_sources
    ADD CONSTRAINT expense_sources_source_id_fkey FOREIGN KEY (source_id)
        REFERENCES account_platform.resources(id);

ALTER TABLE ONLY budget_savings.expenses
    ADD CONSTRAINT expenses_category_id_fkey FOREIGN KEY (category_id)
        REFERENCES budget_savings.categories(id);

ALTER TABLE ONLY budget_savings.expenses
    ADD CONSTRAINT expenses_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY budget_savings.expenses
    ADD CONSTRAINT expenses_payer_id_fkey FOREIGN KEY (payer_id) REFERENCES account_platform.accounts
        (id);

ALTER TABLE ONLY budget_savings.expenses
    ADD CONSTRAINT expenses_receipt_media_id_fkey FOREIGN KEY (receipt_media_id)
        REFERENCES account_platform.resources(id);

ALTER TABLE ONLY budget_savings.expenses
    ADD CONSTRAINT expenses_space_id_fkey FOREIGN KEY (space_id) REFERENCES budget_savings.spaces(id);

ALTER TABLE ONLY budget_savings.export_permissions
    ADD CONSTRAINT export_permissions_grant_id_fkey FOREIGN KEY (grant_id)
        REFERENCES account_platform.resource_grants(id);

ALTER TABLE ONLY budget_savings.export_requests
    ADD CONSTRAINT export_requests_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES account_platform.export_jobs(id);

ALTER TABLE ONLY budget_savings.fund_links
    ADD CONSTRAINT fund_links_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.fund_links
    ADD CONSTRAINT fund_links_fund_id_fkey FOREIGN KEY (fund_id) REFERENCES budget_savings.funds(id);

ALTER TABLE ONLY budget_savings.fund_links
    ADD CONSTRAINT fund_links_source_id_fkey FOREIGN KEY (source_id)
        REFERENCES account_platform.resources(id);

ALTER TABLE ONLY budget_savings.funds
    ADD CONSTRAINT funds_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY budget_savings.funds
    ADD CONSTRAINT funds_space_id_fkey FOREIGN KEY (space_id) REFERENCES budget_savings.spaces(id);

ALTER TABLE ONLY budget_savings.fx_snapshots
    ADD CONSTRAINT fx_snapshots_confirmed_by_fkey FOREIGN KEY (confirmed_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.fx_snapshots
    ADD CONSTRAINT fx_snapshots_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.history
    ADD CONSTRAINT history_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES account_platform.accounts
        (id);

ALTER TABLE ONLY budget_savings.history
    ADD CONSTRAINT history_resource_id_fkey FOREIGN KEY (resource_id)
        REFERENCES account_platform.resources(id);

ALTER TABLE ONLY budget_savings.movements
    ADD CONSTRAINT movements_approver_fkey FOREIGN KEY (approver) REFERENCES account_platform.accounts
        (id);

ALTER TABLE ONLY budget_savings.movements
    ADD CONSTRAINT movements_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.movements
    ADD CONSTRAINT movements_fund_id_fkey FOREIGN KEY (fund_id) REFERENCES budget_savings.funds(id);

ALTER TABLE ONLY budget_savings.movements
    ADD CONSTRAINT movements_grant_id_fkey FOREIGN KEY (grant_id) REFERENCES account_platform.resource_grants
        (id);

ALTER TABLE ONLY budget_savings.movements
    ADD CONSTRAINT movements_requested_by_fkey FOREIGN KEY (requested_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.movements
    ADD CONSTRAINT movements_reverses_movement_id_fkey FOREIGN KEY (reverses_movement_id)
        REFERENCES budget_savings.movements(id);

ALTER TABLE ONLY budget_savings.obligation_approvals
    ADD CONSTRAINT obligation_approvals_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.recurring_candidates
    ADD CONSTRAINT recurring_candidates_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.recurring_candidates
    ADD CONSTRAINT recurring_candidates_rule_id_fkey FOREIGN KEY (rule_id)
        REFERENCES budget_savings.recurring_rules(id);

ALTER TABLE ONLY budget_savings.recurring_rules
    ADD CONSTRAINT recurring_rules_category_id_fkey FOREIGN KEY (category_id)
        REFERENCES budget_savings.categories(id);

ALTER TABLE ONLY budget_savings.recurring_rules
    ADD CONSTRAINT recurring_rules_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY budget_savings.settlements
    ADD CONSTRAINT settlements_decided_by_fkey FOREIGN KEY (decided_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.settlements
    ADD CONSTRAINT settlements_expense_id_fkey FOREIGN KEY (expense_id)
        REFERENCES budget_savings.expenses(id);

ALTER TABLE ONLY budget_savings.settlements
    ADD CONSTRAINT settlements_receiver_id_fkey FOREIGN KEY (receiver_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.settlements
    ADD CONSTRAINT settlements_reverses_settlement_id_fkey FOREIGN KEY (reverses_settlement_id)
        REFERENCES budget_savings.settlements(id);

ALTER TABLE ONLY budget_savings.settlements
    ADD CONSTRAINT settlements_sender_id_fkey FOREIGN KEY (sender_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY budget_savings.settlements
    ADD CONSTRAINT settlements_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id);

ALTER TABLE ONLY budget_savings.spaces
    ADD CONSTRAINT spaces_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);
