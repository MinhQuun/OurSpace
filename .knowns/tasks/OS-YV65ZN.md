---
id: OS-YV65ZN
title: Stage04 — Album Trash HTTP command
status: done
priority: medium
labels: []
createdAt: '2026-11-30T11:49:34.879Z'
updatedAt: '2026-11-30T11:53:00.809Z'
completedAt: '2026-11-30T11:53:00.809Z'
timeSpent: 0
---
# Stage04 — Album Trash HTTP command

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.102: owner-confirmed DELETE album with exact payload/current version and runtime grant; real HTTP trash/retry/restore preserves original media.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 DELETE requires exact confirmed DTO, canonical version, owner authorization and origin/session safeguards.
- [x] #2 Real HTTP trash/retry hides album, preserves original; M10 restore returns original album/membership; stale/foreign/invalid denied.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add AlbumService.trash and DELETE dispatch using existing update budget, explicit runtime grant. Separate real HTTP fixture to avoid conflating request budgets with other album tests. Provision/lint/typecheck/build/test/scan/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Provision/lint/typecheck/build PASS; HTTP2/2 PASS16.9s. PUSHED69ed9da8c8c7a4e8593db886fbf9eb9e47ed3c33; origin/master exact SHA.
<!-- SECTION:NOTES:END -->

