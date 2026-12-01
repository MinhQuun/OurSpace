---
id: OS-HVSH5J
title: Stage04 - Favorite HTTP contract
status: done
priority: medium
labels: []
createdAt: '2026-11-27T06:19:05.919Z'
updatedAt: '2026-11-27T06:22:00.544Z'
completedAt: '2026-11-27T06:22:00.544Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Favorite HTTP contract

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Expose own favorite state/version in readable detail; strict set/unset PATCH uses personal version, current access and common transport protections.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Detail exposes only caller favorite and string version, gated by media ACL.
- [x] #2 Strict set/unset command validates personal version and boolean; no target account accepted.
- [x] #3 Lint/typecheck/build and actual HTTP tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Reuse detail GET/PATCH security transport. Add exact favorite shape and nonnegative personal-version validation; SQL projection renders version as text. Real HTTP test with two users/shared viewer checks independent state, replay/conflict and revoked access.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
471d682202d895f2427270934dfb23764537b111 pushed exact remote verified. lint/typecheck/build + real HTTP2/2 PASS25.8s. BuildReport Task04.51. Shared-viewer date/favorite ACL covered by preceding PG test; not separately in this HTTP test. UI/filter next.
<!-- SECTION:NOTES:END -->

