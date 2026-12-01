---
id: OS-SP5AGD
title: Stage04 - Atomic cancellation of pending upload intents
status: done
priority: medium
labels: []
createdAt: '2026-11-26T06:17:57.361Z'
updatedAt: '2026-11-26T06:19:55.825Z'
completedAt: '2026-11-26T06:19:55.825Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Atomic cancellation of pending upload intents

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner can cancel pending upload idempotently; completed media cannot be cancelled or deleted by this command.
- [x] #2 Cancellation serializes with finalization; cancelled intents cannot finalize and disappear from recovery list; real DB tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Forward migration for terminal cancelled state and locks; DB race/authorization tests. HTTP/UI cancellation and orphan cleanup follow.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Pushed4ad6874a2e992431b14752dfc7b02f66d5785386 remote equal. DB race1/1 PASS8.971s lint/typecheck PASS; no runtime grant until terminal status integration.
<!-- SECTION:NOTES:END -->

