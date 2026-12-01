---
id: OS-50XVCN
title: Stage04 — Upload date range with explicit timezone foundation
status: done
priority: medium
labels: []
createdAt: '2026-11-28T16:31:29.503Z'
updatedAt: '2026-11-28T16:35:38.372Z'
completedAt: '2026-11-28T16:35:38.372Z'
timeSpent: 0
---
# Stage04 — Upload date range with explicit timezone foundation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Upload calendar bounds use explicit recognized timezone, inclusive days, independent memory dates and existing ACL/filter intersection.
- [x] #2 PostgreSQL verifies midnight and DST boundaries, invalid zone/private hiding and no timestamp mutation.
- [x] #3 Migration/provision/lint/typecheck pass; commit pushed.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
New search function extends0120 with upload dates/timezone resolved through pg_timezone_names; test New York DST and UTC day distinction in actual lifecycle fixture, preserve original timestamp after fixture checks.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration/provision/lint/typecheck PASS; PostgreSQL46.584s PASS timezone midnight/DST/private tests. Commit75a8f33814b25d508bd08e9dc232b9861998725c pushed, remote SHA verified.
<!-- SECTION:NOTES:END -->

