---
id: OS-QMYJBE
title: CI database migration diagnostics — preserve PostgreSQL stderr
status: in-progress
priority: high
labels:
  - ci
  - database
  - migrations
  - diagnostics
createdAt: '2026-12-08T12:55:21.859Z'
updatedAt: '2026-12-08T12:56:07.515Z'
timeSpent: 0
---
# CI database migration diagnostics — preserve PostgreSQL stderr

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Fix Quality Gates migration failure observability by surfacing psql output captured by local_db.sql on nonzero exit. Run focused regression and application gates, push, and use fresh CI database migration logs to identify any underlying SQL failure.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 `sql()` reprints captured stdout/stderr on psql failure and re-raises the original CalledProcessError.
- [x] #2 Successful `sql()` still returns trimmed stdout, with no stderr noise.
- [ ] #3 Focused failure-path regression, lint/typecheck/build pass; pushed commit produces actionable fresh CI migration output.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add safe captured-output reporting to scripts/local_db.sql failure path. Validate with a focused Python mock that asserts both streams and original exception propagation, then lint/typecheck/build, inspect diff/secret scan, commit/push, and inspect fresh GitHub Quality Gates migration logs.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Focused Python mock verified captured stdout/stderr are emitted and the original CalledProcessError is re-raised; success output remains trimmed. npm run lint, npm run typecheck, npm run build (108 routes) passed. Local Docker DB status is unavailable because Docker Engine access is denied in this workspace; fresh GitHub CI is required to surface the SQL migration error.
<!-- SECTION:NOTES:END -->

