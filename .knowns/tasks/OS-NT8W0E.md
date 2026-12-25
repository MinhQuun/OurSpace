---
id: OS-NT8W0E
title: Stage07.03 — M03 Place Wishlist and Collections
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:25:27.888Z'
updatedAt: '2026-12-25T02:42:50.773Z'
completedAt: '2026-12-25T02:42:50.773Z'
timeSpent: 0
assignee: codex
---
# Stage07.03 — M03 Place Wishlist and Collections

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-03 · AC-M03-15–24,79. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Separate personal/shared lists, notes, priority, explicit ACL and membership visibility independent of Place. Never write M06.
- [x] #2 Concurrent additions, reorder conflicts, remove/archive/trash without cascading. Verify PostgreSQL and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
AC15–24,79. Independent platform resource per list, explicit grants, intersection with Place access, serialized membership adds and versioned edits. Archive and 30 day restore. PostgreSQL and authenticated Chromium desktop/mobile. Recheck AC20 with actual Visits.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
AC20 verified with actual independent Visits in test_m03_visits_history_and_participants 1/1. Integrated authenticated Places/Date Plans desktop/mobile 22/22.
<!-- SECTION:NOTES:END -->

