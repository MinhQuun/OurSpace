---
id: OS-R1V96H
title: Stage06.17 — M05 My/Our Calendar, location, sharing and display settings
status: todo
priority: high
labels:
  - M05
  - stage06
  - P0
createdAt: '2026-12-22T12:59:14.917Z'
updatedAt: '2026-12-22T12:59:14.917Z'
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
- [ ] #1 Create or move Events between My Calendar and Our Calendar with explicit confirmation for sharing or revoke, honest visibility summary, current roles and safe invitation/reminder behavior. Exercise AC-M05-10..27.
- [ ] #2 Persist optional Event location text and support editing category and status. Search authorized locations and preserve Event identity and status without automatic completion.
- [ ] #3 Respect user week start, visible calendars, default view, counter visibility and personal default reminders across mobile and desktop. Verify calendar filters do not grant access or change stored instants or reminders.
<!-- AC:END -->

