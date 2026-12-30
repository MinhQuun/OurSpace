-- Synthetic local development accounts (not authenticated or email-verified).
-- Display names are labels for local testing only; both accounts have equal permissions.
-- UUIDs are fixed because integration and unit tests reference them directly.

BEGIN;

CREATE TEMP TABLE local_fixtures (
    id UUID PRIMARY KEY,
    display_name TEXT NOT NULL
) ON COMMIT DROP;

INSERT INTO local_fixtures (id, display_name) VALUES
    -- Account 1 (Admin)
    ('10000000-0000-4000-8000-000000000001', 'Admin'),
    -- Account 2 (Test)
    ('10000000-0000-4000-8000-000000000002', 'Test');

INSERT INTO account_platform.accounts (id)
SELECT id
FROM local_fixtures
ON CONFLICT (id) DO NOTHING;

INSERT INTO account_platform.profiles (user_id, display_name)
SELECT id, display_name
FROM local_fixtures
ON CONFLICT (user_id) DO NOTHING;

COMMIT;
