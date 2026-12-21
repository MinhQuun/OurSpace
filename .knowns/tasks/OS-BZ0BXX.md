---
id: OS-BZ0BXX
title: Stage06.16 — M05 upcoming, timezone and cross-device parity
status: todo
priority: high
labels:
  - stage06
  - M05
  - P0
createdAt: '2026-12-21T09:32:57.806Z'
updatedAt: '2026-12-21T09:35:14.519Z'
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
- [ ] #1 ACL-filtered upcoming groups show active occurrences, pending invitations, anniversaries and personal reminders on desktop and mobile.
- [ ] #2 Account timezone and format changes preserve timed instants and all-day calendar dates in all views.
- [ ] #3 Verify disconnected save feedback, safe retry and consistent state on mobile and desktop.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Audit current account preference reads and occurrence grouping. Add authorized upcoming groups and filters, then verify DST, all-day dates, reconnect and cross-device state against synthetic sessions.
<!-- SECTION:PLAN:END -->

