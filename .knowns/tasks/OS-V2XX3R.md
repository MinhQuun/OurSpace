---
id: OS-V2XX3R
title: Stage04 — Persist manual album media order
status: done
priority: medium
labels: []
createdAt: '2026-12-01T06:21:54.562Z'
updatedAt: '2026-12-01T09:28:29.591Z'
completedAt: '2026-12-01T09:28:29.591Z'
timeSpent: 0
---
# Stage04 — Persist manual album media order

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.114: add stable order position to media_album, backfill deterministically and use it in album reads while preserving membership identity.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Membership rows persist deterministic 1-based manual position with stable backfill.
- [x] #2 Album-filtered media listing follows manual position; existing member identity and source assets remain unchanged.
- [x] #3 PostgreSQL integration verifies backfill/order/read ACL and no membership loss.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add migration0141 with position column, ordered backfill and nonunique index; replace authorized album-filtered media search ordering with membership position only when album selected, retaining current sort for other scopes. Add DB test with tied timestamps, run migration/lint/typecheck/build/integration; scan/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migrations 0141-0144 pushed in a4a3c4cc5882508026c48ee73bbe8ea32c95c36d; origin/master exact SHA verified. PostgreSQL ordering/backfill/concurrency/ACL regression 3/3 PASS; lint, typecheck, production build and migration checksums PASS.
<!-- SECTION:NOTES:END -->

