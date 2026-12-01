---
id: OS-2E0BJS
title: Stage04 - Keep Separate API and recovery state
status: done
priority: medium
labels: []
createdAt: '2026-11-26T10:16:17.283Z'
updatedAt: '2026-11-26T10:17:58.267Z'
completedAt: '2026-11-26T10:17:58.267Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Keep Separate API and recovery state

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 PATCH separate requires explicit confirmation, live owner and Origin; status retains decision through retry/reload.
- [x] #2 Real HTTP upload creates distinct private media with identical bytes after decision, retries stay idempotent and conflicting reuse is rejected.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Versioned reader includes separate flag; extend bounded PATCH command with mode separate using shared decision budget; actual Next/storage tests.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Local migrations/provisioning/lint/typecheck/build PASS; actual Next HTTP1/1 PASS5.7s. Three formats produce separate private media with exact bytes and durable decision. Commit088815f9ab38a66fd4b42fccf53271f16c98d41d pushed; remote master verified. Next duplicate UI and unresolved-match enforcement.
<!-- SECTION:NOTES:END -->

