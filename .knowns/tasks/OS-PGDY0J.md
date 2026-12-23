---
id: OS-PGDY0J
title: Stage06.4 — add responsive M05 Week View
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
  - week-view
  - desktop
  - mobile
  - authorization
  - timezone
createdAt: '2026-12-09T09:24:02.135Z'
updatedAt: '2026-12-22T13:38:06.656Z'
completedAt: '2026-12-22T13:38:06.656Z'
timeSpent: 851
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M05_COUPLE_CALENDAR_BRD_V1.0.md
fulfills:
  - M05 D01
  - M05 CC-03
  - AC-M05-03
  - AC-M05-15
---
# Stage06.4 — add responsive M05 Week View

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the P0 Week View required by M05 D01, CC-03, AC-M05-03 and AC-M05-15. Extend the existing authenticated canonical-event view so desktop and mobile can navigate one week at a time, separately show all-day events, show timed and overnight events in local time, and keep overlapping events discoverable without drag-and-drop. Preserve server authorization and timezone/date boundaries.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Desktop Week View navigates previous/next week and loads canonical Events for only the visible week through the authenticated calendar API; private/unavailable records are not represented.
- [x] #2 All-day Events are in a separate accessible row; timed and overnight Events appear on every visible day they occupy in the selected timezone; overlapping Events remain individually discoverable.
- [x] #3 Mobile uses a readable week list or compact grid with equivalent navigation and Event access; drag-and-drop is not required for P0.
- [x] #4 Date/range and overnight helper tests plus authenticated desktop/mobile E2E cover week navigation, all-day/timed/overlap visibility and authorization; lint, typecheck, unit/requirements tests and build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect current Calendar page, Month View, API range handling, timezone helpers, E2E fixtures and existing design conventions. 2. Add narrowly scoped Week View and date-range helpers using the canonical M05 Event API; keep all authorization server-side. 3. Add unit tests for week boundaries and day coverage, including overnight/timed and all-day cases. 4. Extend authenticated desktop/mobile E2E for navigation, event visibility and permissions. 5. Run targeted tests, project verification gates and build. 6. Review diff/secret exposure, update Build Report, commit with conventional message and exact Stage/Related body, push master and verify remote SHA.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented responsive Week View route and view switch. The authenticated API returned only the visible week and filtered the second account's private event. Desktop/mobile E2E passed 2/2 with all-day, timed, overlapping and cross-midnight events; week next/previous range, continuation on the next day and mobile viewport overflow were checked. Initial E2E was run against the pre-change production build and could not see the new route; after rebuilding, the fresh synthetic-database run passed. Full gates: lint, typecheck, unit 46 files/227 tests, requirements 18/18 and build 109 routes passed. The disposable synthetic database was dropped. Awaiting independent review.

06.16.1 • Independent reviewer review_m05_views confirmed AC1–4 and REV-0039 after display timezone projection, Today rollover fix and requirements 18/18. Account calendar views fetch a 2-day margin and clip to the requested dates. Tokyo/UTC week boundary, 12h/24h, overnight and all-day assertions passed desktop and Pixel 7. Lint, typecheck, build and full unit tests passed.
<!-- SECTION:NOTES:END -->

