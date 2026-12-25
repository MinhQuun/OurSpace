---
id: OS-W7M3R6
title: Stage07.08 — M03 Menu snapshots and personal preferences
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:26:18.306Z'
updatedAt: '2026-12-25T03:00:21.440Z'
completedAt: '2026-12-25T03:00:21.440Z'
timeSpent: 0
assignee: codex
---
# Stage07.08 — M03 Menu snapshots and personal preferences

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-06 · AC-M03-48–49,52–54. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Optional dishes, drinks, want-to-try and per-Visit snapshots survive current price changes.
- [x] #2 Separate per-account Favorite and Revisit, consent for both-love filter. Test access and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Menu snapshots and personal preferences, exercise AC-M03-48–49,52–54, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementing optional menu, per-Visit price snapshots and independent per-account Place preferences.

Migration 0333 and optional menu UI cover independent personal Favorite/Revisit, explicit sharing, want-to-try/favorite dish, per-Visit price/name snapshots, own dish review. PostgreSQL 1/1 and authenticated desktop/mobile menu.spec 2/2; lint/typecheck/build passed. Base deb17c4181c0b4abf3adff5bd5ba677af6740327 plus this milestone.
<!-- SECTION:NOTES:END -->

