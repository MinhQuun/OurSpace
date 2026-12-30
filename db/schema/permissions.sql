-- Schema / Permissions

ALTER TABLE ONLY app_internal.audit_events FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.auth_rate_buckets FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.auth_rate_policies FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.auth_verifier FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.binary_objects FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.command_receipts FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.outbox FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.pairing_request_budgets FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.pairing_request_policies FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.password_recovery_consumptions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.resource_role_policies FORCE ROW LEVEL SECURITY;

ALTER TABLE app_internal.audit_events ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.auth_rate_buckets ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.auth_rate_policies ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.auth_verifier ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.binary_objects ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.command_receipts ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.outbox ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.pairing_request_budgets ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.pairing_request_policies ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.password_recovery_consumptions ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.resource_role_policies ENABLE ROW LEVEL SECURITY;

GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;
