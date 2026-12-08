---
id: OS-QMYJBE
title: CI database migration diagnostics — preserve PostgreSQL stderr
status: done
priority: high
labels:
  - ci
  - database
  - migrations
  - diagnostics
createdAt: '2026-12-08T12:55:21.859Z'
updatedAt: '2026-12-08T13:12:30.380Z'
completedAt: '2026-12-08T13:12:30.380Z'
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
- [x] #3 Focused failure-path regression, lint/typecheck/build pass; pushed commit produces actionable fresh CI migration output.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add safe captured-output reporting to scripts/local_db.sql failure path. Validate with a focused Python mock that asserts both streams and original exception propagation, then lint/typecheck/build, inspect diff/secret scan, commit/push, and inspect fresh GitHub Quality Gates migration logs.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Focused Python mock verified captured stdout/stderr are emitted and the original CalledProcessError is re-raised; success output remains trimmed. npm run lint, npm run typecheck, npm run build (108 routes) passed. Local Docker DB status is unavailable because Docker Engine access is denied in this workspace; fresh GitHub CI is required to surface the SQL migration error.

Quality Gates run #643 completed the fresh PostgreSQL migration, seed, complete migration integration suite (`npm run test:db`), runtime provisioning, and failure-propagation probe successfully. It passed lint, typecheck, unit tests, requirements, repository secret/history audit, dependency audit, build, general E2E, media setup, and all database checks. The workflow then failed in the Photobook desktop/mobile E2E at the aspect-ratio assertion on e2e/photobook-ui.spec.ts:1550: a live page-flip animation distorted the measured bounding box. No SQL migration failure reproduced; the E2E issue is a separate follow-up.
<!-- SECTION:NOTES:END -->

