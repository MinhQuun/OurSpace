---
id: OS-96YG6Z
title: Stage06.6 — Add responsive M05 Agenda View
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
  - agenda
  - desktop
  - mobile
  - authorization
  - timezone
  - e2e
createdAt: '2026-12-10T06:43:42.740Z'
updatedAt: '2026-12-22T13:13:59.276Z'
completedAt: '2026-12-22T13:13:59.276Z'
timeSpent: 354
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage06.6 — Add responsive M05 Agenda View

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement a real authenticated Agenda View for M05 using the canonical ACL-filtered Event API. Support bounded date-range navigation and selecting visible dates; group Events by local date and separate all-day/timed entries; preserve saved timezone and multi-day semantics; provide loading, error and retry states; ensure responsive desktop/mobile behavior. Add focused unit and authenticated E2E coverage.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Route /calendar/agenda uses the existing authenticated, ACL-filtered event API over bounded date ranges and has previous/next/today/range navigation with loading, error and retry feedback.
- [x] #2 Events are grouped by date into all-day/timed sections, sorted without hiding overlaps, and preserve event-local timezone and multi-day continuation details.
- [x] #3 Desktop and mobile display the date groups and month/week/day navigation without horizontal overflow or placeholder data.
- [x] #4 Unit tests cover range bounds, day grouping/order and continuation/timezone labels; authenticated E2E proves private-event exclusion and range navigation on desktop/mobile.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect approved M05 Agenda acceptance and API date-range bounds. 2. Build a focused Agenda feature from date/segment helpers and the existing ACL-filtered endpoint. 3. Add unit regressions and extend authenticated synthetic-calendar E2E on desktop/mobile. 4. Run lint, typecheck, full unit/requirements, build and focused E2E; fix failures. 5. Review staged diff/secrets, update Build Report, commit with Stage: 06.6 / Related: M05 P0-M05-01 / OS-96YG6Z, push and verify remote SHA.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented `/calendar/agenda` as an ACL-filtered 14-day event timeline. It groups authorized entries by local date, separates all-day/timed items, reuses M05's saved-timezone and multi-day display rules, supports previous/next/today/date navigation, and links all four views from Month/Week/Day/Agenda. Unit tests cover a continuous range across DST and multi-day/overlapping grouping. Authenticated two-account E2E passed desktop/mobile (2/2), including private-event exclusion, leap-day date range, overnight rows and adjacent range navigation; synthetic database dropped. `npm run lint`, `npm run typecheck`, requirements (18/18), production build (111 routes), and full Vitest (48 files / 242 tests) passed. One initial full Vitest run concurrent with the Next build hit the unrelated private-storage 5s timeout; rerunning the full suite after build completed passed 242/242. No changed-file credential marker matches.

2026-12-22 • REV-0041. Agenda now queries and pages by the selected 7 or 14 days, including leap day, overnight labels and private exclusion. Independent reviewer review_m05_views accepted all four task criteria after re-review. Local desktop and Pixel 7 calendar.spec.ts passed 2/2 on migrated ourspace_m05_search_cbaacc8579d8. M05 PostgreSQL 8/8, Vitest 321/321, requirements 18/18, lint, typecheck and production build passed. Account-level timezone preferences and other P0 requirements remain tracked separately.
<!-- SECTION:NOTES:END -->

