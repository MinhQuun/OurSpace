---
id: OS-GD3CWD
title: Stage04 - Versioned personal favorite command
status: done
priority: medium
labels: []
createdAt: '2026-11-27T00:33:13.241Z'
updatedAt: '2026-11-27T06:19:03.187Z'
completedAt: '2026-11-27T06:19:03.187Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Versioned personal favorite command

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Set favorite state for session actor only; live read authorization, personal version and replay receipts; no shared metadata mutation or grant creation.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Set/unset affects caller only; viewer may manage their own favorite without media edit rights.
- [x] #2 Retry cannot overwrite newer choice; stale/concurrent version conflicts; revoked access/session denied.
- [x] #3 Lint/typecheck/migration/provision and PostgreSQL integration pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Serialize actor/session and media authorization, compare personal favorite version, receipt after live authorization, audit atomically. Reuse sharing integration to test owner/viewer independence, retry/mismatch/stale/race and revoked state; no shared activity emitted.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Recovered after usage limit: 9949555d48a0d4ef7d0adf28168cd97dabc97280 push and remote verified in previous turn. Lint/typecheck/migration/provision and PG lifecycle PASS29.460s. BuildReport Task04.50.
<!-- SECTION:NOTES:END -->

