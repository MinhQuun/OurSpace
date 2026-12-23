---
id: OS-R1V96H
title: Stage06.17 — M05 My/Our Calendar, location, sharing and display settings
status: done
priority: high
labels:
  - M05
  - stage06
  - P0
createdAt: '2026-12-22T12:59:14.917Z'
updatedAt: '2026-12-23T01:52:29.635Z'
completedAt: '2026-12-23T01:52:29.635Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage06.17 — M05 My/Our Calendar, location, sharing and display settings

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement CC-07/08/15/16 gaps discovered while mapping approved M05 D02/D04/D05. Preserve per-Event ACL independently from calendar selection and user display filters.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Create or move Events between My Calendar and Our Calendar with explicit confirmation for sharing or revoke, honest visibility summary, current roles and safe invitation/reminder behavior. Exercise AC-M05-10..27.
- [x] #2 Persist optional Event location text and support editing category and status. Search authorized locations and preserve Event identity and status without automatic completion.
- [x] #3 Respect user week start, visible calendars, default view, counter visibility and personal default reminders across mobile and desktop. Verify calendar filters do not grant access or change stored instants or reminders.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Use the platform's actual role options, grant and revoke commands for confirmed My/Our moves. Add location and status/category edit support with explicit versions and authenticated search. Persist personal calendar display settings separately from object permissions. Verify negative grants, idempotence, cross-device behavior and no unauthorized linked metadata.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
06.17 • Audit found that the platform supports versioned Event grants for viewer/editor in migration 0195 and revocation fences in 0291. Implement My/Our as the current grant scope, keeping display filters independent of ACL.

06.17 evidence on local source: migration 0303 persists Event location and includes it in versioned edits, creation replay hash, revision history, authorized detail/list/recurrence and location search/export. Sharing defaults private; confirmed grant/revoke uses existing ACL API and detail reports current role and calendar scope. Only owners may complete Events and SQL closes enabled future reminders. Integration test_m05 passed 8/8 on synthetic DB; authenticated attendance + detail E2E passed desktop/mobile 2/2 after these edits. Lint, typecheck, 329 unit tests, requirements 18/18 and 120-route build passed. AC3 remains open for persisted per-account display settings.

AC3 verified: account settings persist and reload on desktop and Pixel 7. Saved Sunday week start, Agenda default, shared calendar hidden, counter hidden, and 60-minute personal reminder default. Calendar-root navigation honors Agenda. Reminder defaults prefill only until the user saves an Event reminder; E2E confirms no reminder row is created automatically. Sunday Month and Week date helpers plus private/shared visibility helper have unit tests. Final M05 integration suite passed 9/9; full authenticated M05 E2E on fresh synthetic DB passed 14/14 (7 desktop, 7 Pixel 7); lint, typecheck, 330 unit tests, 18 requirements and 122-route production build passed. Stage-wide task does not close other M05 tasks.
<!-- SECTION:NOTES:END -->

