---
id: OS-YBH230
title: Stage05.68 — Restore publication history list rendering
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - publication-history
  - restore
  - ui
  - e2e
createdAt: '2026-12-10T03:58:20.263Z'
updatedAt: '2026-12-10T04:30:44.328Z'
completedAt: '2026-12-10T04:30:44.328Z'
timeSpent: 0
fulfills:
  - M01 PB-11
  - UC-M01-12
  - P0-M01-08
---
# Stage05.68 — Restore publication history list rendering

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 PB-11 / UC-M01-12 / P0-M01-08. Diagnose and fix the authenticated publication history panel that receives 26 publication snapshots successfully from the API but fails to render the newest history item in the real browser, then verify pagination, preview, and restoration UI behavior.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The authenticated history UI renders all publication fields from the API response and exposes the newest milestone in the list.
- [x] #2 Pagination, preview, back-to-history navigation, and loading/error/retry states work in the real browser without duplicate controls or hidden-state ambiguity.
- [x] #3 The real PB-11 publication history and restore UI regression passes on desktop and mobile against a fresh synthetic PostgreSQL database.
- [x] #4 Lint, typecheck, full unit suite, requirements checks, and production build pass; no test assertion is weakened to hide the failure.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Reproduce on a fresh synthetic PostgreSQL database and inspect the actual DOM/accessibility tree after the history endpoint succeeds. 2. Identify the cause in HistoryPage/PublicationHistory and fix rendering or test assumptions without weakening assertions. 3. Run PB-11 history + restore Playwright on desktop/mobile, then lint, typecheck, unit, requirements, and production build. 4. Review changed-file secret scan and diff; commit/push source/task with Stage/Related syntax; update/push Build Report with SHA and remaining work.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
The PB-11 API returned all expected publication rows, while the UI rendered two closed history controls and no panel. Root cause: neighboring `PublicationHistory` and `PhotobookPublishPermissionManager` siblings shared the same React key (`book.id`). They now have distinct stable keys (`history:${book.id}` and `publish-permission:${book.id}`).

The real browser regression verifies that the loading status remains visible while the authenticated history request is held, then exercises owner-only milestones, paging, preview, back navigation, compare, an injected 503 with retry, restore, and canonical refresh. It passed on desktop and mobile (1/1 each) against fresh synthetic database `ourspace_e2e_pbhistory`, which was dropped after testing. `npm run lint`, `npm run typecheck`, `npm test -- --run` (46 files / 234 tests), `npm run test:requirements` (18 tests), and `npm run build` (109 routes) passed. No test assertion was weakened; temporary diagnostics and WebSocket changes were removed.
<!-- SECTION:NOTES:END -->

