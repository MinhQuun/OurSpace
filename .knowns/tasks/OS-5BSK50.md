---
id: OS-5BSK50
title: Stage05.21 — M01 Advanced Editor rotate and reorder Page elements
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - advanced-editor
  - rotation
  - layers
createdAt: '2026-12-06T07:42:42.519Z'
updatedAt: '2026-12-06T08:04:00.961Z'
completedAt: '2026-12-06T08:03:45.092Z'
timeSpent: 1242
---
# Stage05.21 — M01 Advanced Editor rotate and reorder Page elements

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the next Advanced Editor slice from Approved Master Spec §§6.4–6.5 and AC-17/AC-18: rotate existing text/image elements and change their persisted layer order. Preserve IDs and content, current ACL/Draft/version checks, idempotency/audit/outbox, and desktop/mobile usability. This task does not claim Advanced Editor P0 complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Draft Advanced Editor can move selected existing elements to front/back (and adjacent layer where applicable); persisted order is stable after reload and does not alter element IDs, text, mediaId/variantId, or geometry.
- [x] #2 Versioned database commands recheck current Book/Page ACL and Draft state, fence Page version, use idempotency receipts, and write one audit/outbox event; stale, revoked, or Published writes do not persist.
- [x] #3 Authenticated PostgreSQL integration plus desktop/mobile E2E verify rotation/order persistence, exact retry, source identity, stale versions, and current private-page authorization.
- [x] #4 Lint, typecheck, relevant unit/DB/browser tests, production build, focused report entry, task-sized commits, and remote push are verified.
- [x] #5 Draft Advanced Editor rotates existing text/image elements using accessible numeric controls; saved angles survive reload and viewport changes.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Re-read Approved Master Spec §6.4–6.5 and AC-17/AC-18, Goal Stage05, current Review Findings, Code Rules, and the installed Next client docs before source edits. 2. Inspect the current page JSON contract and Yjs collaboration boundary; choose a persisted representation for rotation and element order without breaking other renderers or POC version/ACL guarantees. 3. Add a versioned server/database command and accessible rotate/layer controls for supported text/image elements. 4. Add regression tests for exact retry, stale versions, ACL revocation/private-page access, element identity/content preservation, stable order after reload, and published-state fencing; exercise desktop/mobile UI. 5. Run lint, typecheck, full relevant tests, PostgreSQL, audit, and build; inspect diff/secrets. 6. Commit/push the implementation, verify origin/master, append Build Report evidence, commit/push report, and close the task only after remote verification.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Completed and verified 2026-12-06. Focused PostgreSQL migration integration passed exact retry, identity/content/media preservation, single audit/outbox event, stale/revoked/published denial. Photobook E2E passed desktop/mobile (2/2), including numeric rotation persistence and layer ordering. Lint/typecheck, Vitest 33 files/160 tests, requirements 18/18, build 107 pages passed. Source e9aa2cd7cead97778cb082b8d9abb3b5e5eeb13b and report 6cdb652 pushed; remote SHA verified.
<!-- SECTION:NOTES:END -->

