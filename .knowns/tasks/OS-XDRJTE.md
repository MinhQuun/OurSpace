---
id: OS-XDRJTE
title: Stage04 — Album cover HTTP commands
status: done
priority: medium
labels: []
createdAt: '2026-11-30T06:49:15.318Z'
updatedAt: '2026-11-30T06:52:55.594Z'
completedAt: '2026-11-30T06:52:55.594Z'
timeSpent: 0
---
# Stage04 — Album cover HTTP commands

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.99: strict PUT set/clear cover, bounded request/current version, detail only returns readable cover reference. Real HTTP privacy regression.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 PUT validates exact cover DTO and returns version conflicts without implicit sharing.
- [x] #2 Detail cover reference null when private/inaccessible; authenticated HTTP tests verify set/retry/clear/stale/invalid.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add AlbumService.cover, detail safe scalar projection, route PUT uses existing update budget and bounded authenticated mutation handler, explicit grants. Extend HTTP scenario; checks/build/provision/tests/scan/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Provision/lint/typecheck/build PASS; HTTP PASS13.7s. PUSHED05b960b82eccd4005320220b41e500ad5b00bd1a; origin/master exact SHA.
<!-- SECTION:NOTES:END -->

