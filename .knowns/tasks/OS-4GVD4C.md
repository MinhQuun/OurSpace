---
id: OS-4GVD4C
title: Stage06.10 — M05 per-account in-app reminders and quiet hours
status: todo
priority: high
labels:
  - stage06
  - M05
  - P0
  - reminders
  - notifications
  - authorization
  - database
  - desktop
  - mobile
createdAt: '2026-12-21T04:09:15.887Z'
updatedAt: '2026-12-21T04:09:15.887Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D13
  - M05 D14
  - M05 D15
  - M05 D16
  - M05 CC-11
  - M05 BR-M05-25..31
  - AC-M05-41..46
---
# Stage06.10 — M05 per-account in-app reminders and quiet hours

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement approved P0 M05 reminder settings and in-app delivery with separate per-account configurations, deduplication, cancellation/reschedule, quiet-hours behavior, and permission rechecks.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 A and B can independently configure multiple in-app reminder offsets and enable/disable settings for the same Event/occurrence.
- [ ] #2 Reminder delivery is idempotent per recipient/config/occurrence, rechecks Event and linked-content ACL at dispatch, and does not reveal private or unrevealed M08 data.
- [ ] #3 Edit, reschedule, cancel, series exception, revoke and reconnect correctly fence pending reminder work and never replay completed delivery.
- [ ] #4 Quiet hours follow per-account settings and an explicit no-digest/no-send policy without silently shifting Event times.
- [ ] #5 PostgreSQL and authenticated desktop/mobile E2E prove recipient isolation, dedupe, lifecycle/revoke, quiet-hours and private-content redaction.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Read approved CC-11, D13-D16 and AC-M05-41..46; inspect M10 notification/outbox interfaces. Implement reminder config and P0 in-app delivery only; use idempotent transactional scheduling and ACL rechecks. Verify fresh DB, two-account UI E2E and exact-source CI.
<!-- SECTION:PLAN:END -->

