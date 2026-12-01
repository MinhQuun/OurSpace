---
id: OS-FE0XVG
title: Stage04 - ACL-scoped exact-content duplicate candidates
status: done
priority: medium
labels: []
createdAt: '2026-11-26T06:38:01.909Z'
updatedAt: '2026-11-26T10:04:10.190Z'
completedAt: '2026-11-26T10:04:10.190Z'
timeSpent: 0
assignee: codex
---
# Stage04 - ACL-scoped exact-content duplicate candidates

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Lookup matches original hash and size for readable media including independent shared copies, without returning blob coordinates or private originals.
- [x] #2 Real PostgreSQL tests cover private isolation, sharing, copy lifecycle, content mismatch, revoke and session revocation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Forward migration for bounded UUID-paginated duplicate candidates; reuse source ACL. Extend real sharing lifecycle integration test. HTTP and resolution commands follow as separate small tasks.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Real PostgreSQL lifecycle/pagination test PASS10.486s; lint/typecheck PASS. Commit4da3643e3c99792b9133b305e900ad7b679fbf75 pushed and remote master verified. Runtime/API and explicit resolution remain next.
<!-- SECTION:NOTES:END -->

