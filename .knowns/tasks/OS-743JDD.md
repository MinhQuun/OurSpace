---
id: OS-743JDD
title: Stage04 - Cancel queued and recoverable uploads from UI
status: done
priority: medium
labels: []
createdAt: '2026-11-26T06:23:56.020Z'
updatedAt: '2026-11-26T06:28:47.584Z'
completedAt: '2026-11-26T06:28:47.584Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Cancel queued and recoverable uploads from UI

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Pending and failed reserved items can be cancelled; completed items stay preserved and terminal status is rendered.
- [x] #2 Desktop/mobile browser tests verify server cancellation and recovery list removal without deleting completed media.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add idle cancellation controls and reconcile409 to completed; handle externally cancelled status before retry/reselection. Active transfer abort/pause remains separate.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/build PASS; real desktop/mobile E2E 2/2 PASS8.3s. Fixed rendered-copy mutation by resolving canonical queue item. Commit12d5085588eb5332724784aad30665e9dd38102c pushed and remote master SHA verified. Active-transfer pause/cancel remains separate.
<!-- SECTION:NOTES:END -->

