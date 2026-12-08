---
id: OS-D7ANC3
title: Stage06.3 — M05 responsive Event creation from selected date
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
  - event-create
  - timezone
  - mobile
  - authorization
createdAt: '2026-12-07T06:25:15.813Z'
updatedAt: '2026-12-07T06:43:56.109Z'
completedAt: '2026-12-07T06:43:56.109Z'
timeSpent: 1095
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M05_COUPLE_CALENDAR_BRD_V1.0.md
fulfills:
  - P0-M05-02
---
# Stage06.3 — M05 responsive Event creation from selected date

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add the real M05 Event create flow from the selected Month View date. Use the canonical authenticated POST API, keep visibility Private by default, support all-day and timed events with IANA timezone and explicit overlap-offset choice, validate inputs and DST gaps, and make network retries idempotent. On success, reload the authorized month range and show the created canonical event on its date. Do not implement edit/RSVP here.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Create action opens from the selected Month View date with the date prefilled, category Personal, and Private visibility; partner account cannot read the new canonical Event.
- [x] #2 All-day save persists a date-only Event without requiring a time; timed save persists the user-entered IANA timezone, local wall time and selected UTC offset, with no invented end time.
- [x] #3 DST gaps and invalid time ranges are rejected on the form without a POST or Event row; repeated local times require the user to choose an offset.
- [x] #4 If the server stores an Event but the response is lost, retrying the unchanged form reuses the same command ID and yields the same Event ID exactly once; success refreshes the authorized month range.
- [x] #5 Form errors preserve entered input and never claim save success; authenticated desktop/mobile E2E covers all-day/timed, private ACL, retry idempotency, validation and responsive controls.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read BR-M05-01..03, D03/D04, CC-02/06 and AC-M05-06..09/14/73; inspect canonical POST API, time resolver, and current Month View form/accessibility patterns. 2. Define a single-page inline create flow prefilled with the selected date and Private visibility. 3. Implement all-day and timed form state, IANA-zone offset candidates, DST-gap/overlap handling, validation, stable command ID per unchanged submission, and authenticated POST retry behavior. 4. Refresh through the permission-filtered range API after success; never synthesize a successful event. 5. Add unit coverage and authenticated desktop/mobile PostgreSQL E2E for all-day, timed timezone, invalid DST, retry idempotency, permissions, validation and mobile usability. 6. Run lint, typecheck, full Vitest, requirements, build, E2E, staged diff/secret review; commit and push source, report, and Known task closure separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Starting after Stage06.2 source/report/Knows commits were pushed and verified through the GitHub commit API. Stage06.2 closes Month View only; this task adds the currently missing real Event creation entry.

Completed and pushed the responsive M05 private Event create flow. Source commit d935848a9977cd17cbb09b7312c178dff2731c12; overlap regression commit 9ecb8db; Build Report commit 9044284. Validation passed: lint, typecheck, targeted Vitest 3 files/12 tests, requirements 18/18, production build 108 generated pages/routes, authenticated desktop/mobile E2E 2/2, diff check, staged secret scan 0 findings. E2E covered stored-then-lost response retry returning the same event ID exactly once, partner ACL exclusion, all-day, Europe/Paris timed storage, New York repeated-hour offset selection and DST gap rejection.
<!-- SECTION:NOTES:END -->

