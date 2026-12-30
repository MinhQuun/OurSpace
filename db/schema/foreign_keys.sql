-- Schema / Foreign Keys

ALTER TABLE ONLY app_internal.audit_events
    ADD CONSTRAINT audit_events_actor_id_command_id_fkey FOREIGN KEY (actor_id, command_id)
        REFERENCES app_internal.command_receipts(actor_id, command_id) ON DELETE RESTRICT;

ALTER TABLE ONLY app_internal.auth_rate_buckets
    ADD CONSTRAINT auth_rate_buckets_action_fkey FOREIGN KEY (action)
        REFERENCES app_internal.auth_rate_policies(action);

ALTER TABLE ONLY app_internal.binary_objects
    ADD CONSTRAINT binary_objects_resource_id_fkey FOREIGN KEY (resource_id)
        REFERENCES account_platform.resources(id) ON DELETE RESTRICT;

ALTER TABLE ONLY app_internal.command_receipts
    ADD CONSTRAINT command_receipts_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY app_internal.outbox
    ADD CONSTRAINT outbox_actor_id_command_id_fkey FOREIGN KEY (actor_id, command_id)
        REFERENCES app_internal.command_receipts(actor_id, command_id) ON DELETE RESTRICT;

ALTER TABLE ONLY app_internal.pairing_request_budgets
    ADD CONSTRAINT pairing_request_budgets_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY app_internal.pairing_request_budgets
    ADD CONSTRAINT pairing_request_budgets_action_fkey FOREIGN KEY (action)
        REFERENCES app_internal.pairing_request_policies(action) ON DELETE RESTRICT;
