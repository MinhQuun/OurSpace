---
id: OS-V2XX3R
title: Stage04 — Persist manual album media order
status: in-progress
priority: medium
labels: []
createdAt: '2026-12-01T06:21:54.562Z'
updatedAt: '2026-12-01T06:22:10.552Z'
timeSpent: 0
---
# Stage04 — Persist manual album media order

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.114: add stable order position to media_album, backfill deterministically and use it in album reads while preserving membership identity.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Membership rows persist deterministic 1-based manual position with stable backfill.
- [ ] #2 Album-filtered media listing follows manual position; existing member identity and source assets remain unchanged.
- [ ] #3 PostgreSQL integration verifies backfill/order/read ACL and no membership loss.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add migration0141 with position column, ordered backfill and nonunique index; replace authorized album-filtered media search ordering with membership position only when album selected, retaining current sort for other scopes. Add DB test with tied timestamps, run migration/lint/typecheck/build/integration; scan/commit/push.
<!-- SECTION:PLAN:END -->

