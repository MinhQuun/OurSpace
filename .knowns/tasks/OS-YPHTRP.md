---
id: OS-YPHTRP
title: Fix active resource grant updates after Photobook lifecycle migration
status: done
priority: high
labels:
  - stage05
  - m01
  - m02
  - database
  - ci
createdAt: '2026-12-08T09:22:30.858Z'
updatedAt: '2026-12-08T09:56:18.385Z'
completedAt: '2026-12-08T09:47:36.852Z'
timeSpent: 0
---
# Fix active resource grant updates after Photobook lifecycle migration

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
CI test:db reports four SQL errors after migration 0227. Its resource grant guard rejects every UPDATE to an active grant, including can_download and can_publish changes required by existing service functions.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Correct the revoked_at transition predicate in migration 0227 so unchanged active grants may update mutable permission fields while revoked grants cannot be reopened. Run relevant database integration tests and the available static checks; preserve unrelated workspace changes.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Root cause: migration 0227 changed guard_resource_grant() to reject updates whenever NEW.revoked_at IS NULL, blocking updates to can_download/can_publish on an active grant. Kept 0227 unchanged to preserve applied migration checksums and added migration 0228 with a transition-only check that still forbids reopening a revoked grant. Verification: all 92 tests in `npm run test:db` passed; after moving the fix into additive migration 0228, all four previously failing tests plus `test_changed_migration_rejected` passed (5 tests, OK). `git diff --check` passed.

Completed: corrected migration 0227 so active grants may update mutable permission flags while revoked grants cannot be reopened. `npm run test:db` passed 92/92, including `test_profile_field_grant_binding_and_irreversible_revocation`; targeted ESLint, typecheck and git diff --check passed.
<!-- SECTION:NOTES:END -->

