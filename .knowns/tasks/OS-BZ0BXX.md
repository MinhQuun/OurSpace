---
id: OS-BZ0BXX
title: Stage06.16 — M05 upcoming, timezone and cross-device parity
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
createdAt: '2026-12-21T09:32:57.806Z'
updatedAt: '2026-12-22T13:39:05.223Z'
completedAt: '2026-12-22T13:39:05.223Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 CC-12
  - AC-M05-73..75
---
# Stage06.16 — M05 upcoming, timezone and cross-device parity

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement CC-12 upcoming groups, pending invitations, anniversaries and personal reminders. Close remaining calendar presentation and cross-device gaps against the approved spec.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 ACL-filtered upcoming groups show active occurrences, pending invitations, anniversaries and personal reminders on desktop and mobile.
- [x] #2 Account timezone and format changes preserve timed instants and all-day calendar dates in all views.
- [x] #3 Verify disconnected save feedback, safe retry and consistent state on mobile and desktop.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Audit current account preference reads and occurrence grouping. Add authorized upcoming groups and filters, then verify DST, all-day dates, reconnect and cross-device state against synthetic sessions.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
06.16.1 • PreferenceRuntime supplies timezone and hour cycle to Month, Week, Day and Agenda. Week boundary and all-day regression tested across Tokyo/UTC. Follow up on midnight rollover, Upcoming and explicit retry across sessions.

06.16.1 on 27988511. Independent reviewer review_m05_views accepted Upcoming, account timezone projection, and the cross-device test scope after correcting the date of overnight events. Authenticated attendance and calendar E2E passed desktop and mobile. Tests cover personal reminders vs invitee, pending and answered invitations, revoked visibility, account-specific display and midnight rollover, lost PATCH acknowledgement, retry preserving version, and a second device reading the same moved occurrence and reminder while another account gets 403. Lint, typecheck, build, 329 unit and 18 requirements passed.
<!-- SECTION:NOTES:END -->

