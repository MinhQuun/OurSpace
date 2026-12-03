---
id: OS-7S3AJ4
title: Stage04 — Complete inherited media sharing commands
status: done
priority: medium
labels: []
createdAt: '2026-10-30T10:00:10.090Z'
updatedAt: '2026-12-01T15:23:22.375Z'
completedAt: '2026-11-25T14:10:17.727Z'
timeSpent: 2261392
assignee: codex
---
# Stage04 — Complete inherited media sharing commands

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Resume uncommitted0089/service/share route after user confirmed OpenCode stopped. Implement explicit confirmed/versioned sharing, Keep Private no implicit revocation, shared copy independent identity/provenance/ACL, and lifecycle/idempotency tests.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner confirms versioned sharing within active Space; retry atomic and stale conflicts denied.
- [x] #2 Shared copy has distinct resource/media, provenance and independent grant lifecycle; original stays private.
- [x] #3 Real DB and relevant runtime/HTTP tests pass; lint/typecheck; commit/push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Preserve inherited WIP, correct SQL identity/locks/confirmation/provenance, validate runtime boundary and budgets, test real DB/HTTP. Do not claim all Stage04 media features.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-11-25 recovery: real DB PASS 8.994s; HTTP PASS 3.8s; lint/typecheck/build retry PASS. Next security advisory pending audit. Preparing scoped commit/push; unrelated WIP preserved.

Pushed 387f114 (implementation/DB test) and 4386f6f (HTTP test); remote SHA verified. Full Stage04 remains incomplete.
<!-- SECTION:NOTES:END -->

