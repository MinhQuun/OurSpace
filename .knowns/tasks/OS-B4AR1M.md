---
id: OS-B4AR1M
title: Stage04 — Gallery album reorder controls
status: done
priority: medium
labels:
  - stage04
  - m02
  - ui
  - reorder
createdAt: '2026-12-01T11:18:18.760Z'
updatedAt: '2026-12-01T11:35:28.818Z'
completedAt: '2026-12-01T11:35:28.818Z'
timeSpent: 0
---
# Stage04 — Gallery album reorder controls

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add desktop/mobile accessible album media reorder controls using the versioned HTTP command. Load all readable album pages before applying a move, retain privacy filtering, draft/retry protections and refresh behavior.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Gallery shows reorder controls only for the selected album when current user can edit its membership/order.
- [x] #2 Up/down actions work with keyboard and touch, preserve ACL-filtered visibility, and disable at visible-list boundaries.
- [x] #3 Each reorder fetches all readable album media pages, submits a versioned idempotent command, and never sends hidden media identifiers.
- [x] #4 Successful reorder refreshes the current album order; conflict/network failure gives a recoverable message and retries reuse the same command payload.
- [x] #5 Desktop and mobile Playwright coverage passes alongside lint, typecheck, build, and relevant DB/API tests.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect Gallery, AlbumFilter, AlbumEditor, and existing M02 UI test harness.
2. Design UI access checks and accessible move controls around API version/idempotency behavior.
3. Implement UI state, pagination, command retry, refresh, and error handling.
4. Add focused desktop/mobile Playwright coverage.
5. Run lint/typecheck/build and related tests; fix failures.
6. Review diff for secrets/unrelated files, commit the UI task, update Build Report, and push to master.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented and committed in 656420f. Lint, typecheck, and production build pass. DB-backed desktop and mobile E2E cases both emitted `ok`, including 51 readable members, exclusion/preservation of one unreadable album member, and byte-identical retry after a lost response. The Playwright parent process hung during managed Node server cleanup after the assertions passed and was interrupted, so the runner command did not return a clean exit status; document this cleanup limitation in Build Report.
<!-- SECTION:NOTES:END -->

