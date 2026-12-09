---
id: OS-JV0BC3
title: Stage05.40 — M01 dependency-safe retention purge
status: done
priority: high
labels:
  - stage05
  - m01
  - m10
  - p0
  - photobook
  - trash
createdAt: '2026-12-08T08:40:58.559Z'
updatedAt: '2026-12-08T09:03:42.809Z'
completedAt: '2026-12-08T09:00:29.393Z'
timeSpent: 0
fulfills:
  - BR-PB-017
  - AC-M01-14
  - AC-M01-15
---
# Stage05.40 — M01 dependency-safe retention purge

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete M01’s 30-day Trash retention by adding an atomic domain cleanup for expired Photobooks. Delete only the trashed Photobook and its page-owned/recovery/link records; preserve M02 original media and source Diary entries. Reject early purge, retain the M10 purged record/audit history, and ensure blocked items do not stop unrelated expired-item cleanup.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 M01 Photobooks remain restorable until expires_at; explicit and scheduled purge before expiry is rejected without changing the Book or Trash record.
- [x] #2 After expiry, cleanup atomically removes the Photobook, Pages, Publications, page/template recovery data, grants and consumer links while retaining original M02 media, source Diary entries, and the M10 purged Trash record.
- [x] #3 Expired items with owned binary objects are skipped safely and remain visible as expired/blocked; one blocked M01 item does not prevent unrelated eligible items from cleanup.
- [x] #4 Database integration coverage verifies expiry boundaries, restore/purge ordering, linked-source preservation, idempotency, and cleanup batch behavior; lint/typecheck and focused tests pass.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented in db/migrations/0227_m01_dependency_safe_purge.sql and scripts/integration_db.py. Focused isolated PostgreSQL lifecycle test passed (including early explicit and scheduled purge rejection, restore, expired purge/idempotency, immutable publication/grant cleanup, page/template recovery, resource links/grants, M02 source media preservation, and binary-object batch skip/retry). npm run lint, npm run typecheck, npm test (43 files/216 tests), npm run test:requirements (18 tests), and npm run build (108 routes) passed.

Final rerun after the database fixtures were extended also passed: synthetic source Diary entry remains after its Photobook snapshot is removed. The task validator has no errors; it emits one warning because this project has no Knowns-managed Docs records yet while the task retains BRD fulfills links.
<!-- SECTION:NOTES:END -->

