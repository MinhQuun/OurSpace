---
id: OS-3M2B7E
title: Stage05.8.2 — delete and restore Photobook Pages safely
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - page-manager
  - recovery
  - delete
createdAt: '2026-12-03T14:21:41.664Z'
updatedAt: '2026-12-05T07:57:27.814Z'
completedAt: '2026-12-05T07:57:27.814Z'
timeSpent: 0
parent: OS-E6ZKM1
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D08
  - AC-46
---
# Stage05.8.2 — delete and restore Photobook Pages safely

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement a confirmed, idempotent, version-fenced M01 Page delete and restore flow. Keep deleted Page content and stable identity recoverable without inventing retention, prevent deleting the final active Page, preserve immutable published snapshots, serialize against concurrent edits, and never delete M02 source media. Add owner/editor authorization and accessible responsive UI feedback.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner and authorized Editor can confirm a Page deletion only with matching Book/Page versions; Page becomes inaccessible to readers and its content remains recoverable with stable ID, order and access mode.
- [x] #2 Restore is idempotent, version-fenced, only available to an authorized manager, returns the same stable Page ID/content/privacy, and cannot restore over a colliding active order; final active Page cannot be deleted.
- [x] #3 Desktop and mobile UI requires explicit confirmation, explains that M02 source media remains intact, offers accessible restore feedback, and never exposes controls to unauthorized roles.
- [x] #4 Fresh PostgreSQL/API, unit and desktop/mobile E2E regressions cover owner/editor/denied roles, stale edit conflict, retry, Page ACL filtering, restore and last Page invariants; lint/typecheck/unit/requirements/build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Add additive migration with delete/restore command functions and scoped runtime grants; preserve deleted records on M10 resources without a retention deadline. 2. Add authenticated API/service validation and error mapping. 3. Add owner/authorized-editor responsive confirmation and restore UI. 4. Add SQL/integration/service/E2E regressions for ACL, idempotency, concurrent edits and recovery. 5. Run required checks, inspect diff/secrets, commit/push source and report separately, confirm CI and reread full Findings.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation pushed as 67cc615d711f95201bab2d73d8d02d78e07729ef. Local verification: lint, typecheck, 27 Vitest files/117 tests, requirements 18/18, production build 41 pages, targeted M01 PostgreSQL integration 1/1, full PostgreSQL integration 73/73, Photobook desktop/mobile E2E 2/2. Quality gates run 47132308267 is in progress; keep status in-review until CI completes.

Closed after later exact-source CI verification. Implementation commit 67cc615d711f95201bab2d73d8d02d78e07729ef is included in later tested HEAD 77b2ef8bc6ec9458dc8d41223d777670b47882d1. GitHub Quality run 496 (47495572501) passed all 34 steps, including full PostgreSQL suite, runtime/Storage/database suites, standard and Photobook desktop/mobile E2E, auth/auth-HTTP, lint, typecheck, unit, requirements, audit and build. The task's focused API/DB, Vitest, lint/typecheck, requirements/build, and responsive browser tests were already green locally.
<!-- SECTION:NOTES:END -->

