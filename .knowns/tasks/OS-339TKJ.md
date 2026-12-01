---
id: OS-339TKJ
title: Stage04 - Media tags HTTP contract
status: done
priority: medium
labels: []
createdAt: '2026-11-27T13:29:14.197Z'
updatedAt: '2026-11-27T13:31:29.800Z'
completedAt: '2026-11-27T13:31:29.800Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Media tags HTTP contract

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Authorized detail returns tag IDs/values only; strict versioned PATCH replaces or clears tags; validate arrays and preserve transport protections.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Detail includes only authorized tag id/value list.
- [x] #2 PATCH rejects malformed/duplicate/empty tags and respects version/replay/access.
- [x] #3 Lint/typecheck/build and real HTTP integration pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Strict tags PATCH shape with current metadata version; detail aggregates sorted ACL-approved tags in same snapshot. HTTP tests initial/replace/replay/invalid/stale/clear/foreign. No extra tag-owner metadata exposed.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
d569448bb9664d2152573e4122c41967713cfded pushed exact remote verified. lint/typecheck/build + HTTP2/2 PASS29.5s; local Storage restarted. BuildReport Task04.57. Tag UI/search next.
<!-- SECTION:NOTES:END -->

