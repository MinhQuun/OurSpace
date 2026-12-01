---
id: OS-7TTTBE
title: Stage04 - Favorite gallery filtering
status: done
priority: medium
labels: []
createdAt: '2026-11-27T06:26:28.027Z'
updatedAt: '2026-11-27T06:31:08.323Z'
completedAt: '2026-11-27T06:31:08.323Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Favorite gallery filtering

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Database ACL-filtered favorites before keyset pagination, scoped cursors, strict HTTP filter and gallery selection with fresh results on return from viewer.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Favorite list returns only own currently-readable favorites before pagination.
- [x] #2 Strict filter/scoped cursors and UI reset prevent mixing result scopes.
- [x] #3 Lint/typecheck/migrate/provision/build and relevant HTTP/browser tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
SQL filters favorites before limit51; reuse safe row projection, scope cursor to filter. UI selector aborts stale requests, resets page, refreshes favorite list on closing viewer. HTTP tests include favorite beyond ordinary first page and cursor mismatch; browser verifies empty/filter switching.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
eee4a85db5a0085558208f0a6b125cd2718f2f4d pushed exact remote verified. lint/typecheck/migrate/provision/build + HTTP/desktop/mobile6/6 PASS1.6m. BuildReport Task04.53 notes unexercised populated-favorite return flow; verify next then remaining M02 P0.
<!-- SECTION:NOTES:END -->

