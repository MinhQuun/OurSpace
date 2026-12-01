---
id: OS-26NPZQ
title: Stage04 - Atomic use-existing upload resolution
status: done
priority: medium
labels: []
createdAt: '2026-11-26T10:07:35.827Z'
updatedAt: '2026-11-26T10:09:45.155Z'
completedAt: '2026-11-26T10:09:45.155Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Atomic use-existing upload resolution

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Confirmed reuse completes an owned pending intent against matching readable media without creating media; retries are idempotent and cancellation/finalization serialize.
- [x] #2 PostgreSQL tests reject private, mismatched, cancelled, revoked and unconfirmed reuse; repeated intents may reuse one media while immutable provenance remains.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add reused terminal marker and partial unique index for original completions; locked owner/session/item command plus source ACL/content validation and receipt audit. No runtime exposure until status/service handles reused state.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
PostgreSQL reuse/cancel2 tests PASS14.458s; expanded reuse races PASS7.977s. Lint/typecheck PASS. Commit3f4e82236216b046876893329f8d84c695622be6 pushed; remote master verified. Next service/status/API then UI; runtime reuse not yet granted.
<!-- SECTION:NOTES:END -->

