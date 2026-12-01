---
id: OS-KDZV37
title: Stage04 - Media search HTTP and scoped cursors
status: done
priority: medium
labels: []
createdAt: '2026-11-27T23:25:32.427Z'
updatedAt: '2026-11-27T23:27:57.229Z'
completedAt: '2026-11-27T23:27:57.229Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Media search HTTP and scoped cursors

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Expose q and exact tag filters combined with favorites; validate duplicate/empty parameters and bind pagination cursor to query scope.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 q/tag/favorites combinations obey ACL and safe projection.
- [x] #2 Cursor rejects changed query scope; malformed/repeated filters rejected.
- [x] #3 Lint/typecheck/build and HTTP integration pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Extend list endpoint q/tag query parameters with strict duplicate/empty validation and transport bound. Hash query/tag/favorites into cursor scope; reuse search SQL for filtered queries. Actual HTTP tests pagination, mismatched scopes, literal search, private/AND tag filters.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
6f6777f84fb84967467b8b88fe286758790fc144 pushed exact remote verified. lint/typecheck/build + HTTP2/2 PASS40.3s; BuildReport Task04.60. Search UI next; broader P0 filters/sort still pending.
<!-- SECTION:NOTES:END -->

