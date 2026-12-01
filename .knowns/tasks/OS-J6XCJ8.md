---
id: OS-J6XCJ8
title: Stage04 — Album permission navigation
status: done
priority: medium
labels: []
createdAt: '2026-12-01T03:51:54.477Z'
updatedAt: '2026-12-01T03:54:37.157Z'
completedAt: '2026-12-01T03:54:37.157Z'
timeSpent: 0
---
# Stage04 — Album permission navigation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.112: expose current album permission management from detail with existing unsaved-draft navigation guard and clear independent media-permission guidance.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Album detail links to canonical object permission management with independent-media notice.
- [x] #2 Dirty draft navigation can be cancelled; saved state can reach owner permission page on desktop/mobile.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Reuse canonical permission route and existing capture-phase draft warning; extend album-library browser scenario to cancel dirty navigation, then discard draft and follow link to verified owner panel. Run lint/typecheck/build/E2E; scan/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/build PASS. Final desktop7.3s/mobile7.9s E2E2/2 PASS19.0s: canonical owner permission page and cancelled dirty navigation; pagination fixture loads full choices before reselect. Preparing commit with task/history.
<!-- SECTION:NOTES:END -->

