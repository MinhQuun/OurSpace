---
id: OS-N482QJ
title: Stage08.01 — M04 Trip date reschedule impact preview and history
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:40.317Z'
updatedAt: '2026-12-25T14:57:57.582Z'
completedAt: '2026-12-25T14:57:57.582Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-06,AC-M04-31
---
# Stage08.01 — M04 Trip date reschedule impact preview and history

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-01. D08. AC-M04-06,31. UC-M04-09. EX-M04-05,19.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Preview impacted days, activities, transport, stays, bookings, checklist due dates and linked M05 events before applying Trip date shift or keep-existing.
- [x] #2 Never claim external bookings changed; flag confirmed bookings for provider recheck and record full change history.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
08.01 verified locally: trip.reschedule_preview and trip.reschedule shift/keep modes, confirmed booking provider-recheck warning, and trip_history audit covered by DB test and desktop/mobile E2E (2/2). Will extend impact counts seamlessly as 08.02-08.04 tables are added.
<!-- SECTION:NOTES:END -->

