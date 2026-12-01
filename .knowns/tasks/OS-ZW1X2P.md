---
id: OS-ZW1X2P
title: Stage04 - Memory date HTTP contract
status: done
priority: medium
labels: []
createdAt: '2026-11-27T00:22:22.083Z'
updatedAt: '2026-11-27T00:24:44.319Z'
completedAt: '2026-11-27T00:24:44.319Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Memory date HTTP contract

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Expose nullable memoryDate in authorized detail and strict date-only PATCH command; retain origin/body/rate/version protections.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Detail returns nullable YYYY-MM-DD under existing ACL.
- [x] #2 PATCH validates exact shape and real calendar date; version/auth/replay protections retained.
- [x] #3 Lint/typecheck/build and actual HTTP tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Reuse protected detail PATCH transport, route exact memoryDate shape to date command, read date in same snapshot as detail. Validate calendar components without timezone conversion; test actual HTTP assign/replay/clear/invalid/foreign.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
7f1ff7393f72a61311c8f0bb0e393557b18d3e3b pushed exact remote verified. Lint/typecheck/build PASS; actual HTTP integration PASS23.3s. BuildReport Task04.47. Next viewer date UI.
<!-- SECTION:NOTES:END -->

