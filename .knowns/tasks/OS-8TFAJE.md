---
id: OS-8TFAJE
title: Stage05.64h — Isolate collaboration rooms after revision changes
status: done
priority: medium
labels: []
createdAt: '2026-12-09T14:22:37.389Z'
updatedAt: '2026-12-18T10:04:32.476Z'
completedAt: '2026-12-18T10:04:32.476Z'
timeSpent: 125
---
# Stage05.64h — Isolate collaboration rooms after revision changes

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB-11 / UC-M01-12. Preserve prior CRDT state and start a fresh generation from restored canonical Page content. Keep generation-one clients compatible.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Generation changes preserve immutable prior collaboration data and seed the next connection from current Page content.
- [x] #2 New-generation rooms cannot reuse an old in-memory Yjs document.
- [x] #3 Verify old-write rejection and new-generation durable edits with real PostgreSQL and WebSockets.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Archive current document/updates transactionally when generation changes, isolate WebSocket room names and client seeding, expose generation in tickets, test reset and fresh reconnection.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Fresh PostgreSQL test passed for generation transition and immutable archive. The live two-provider WebSocket/database regression passed with generation 1 archived, generation 2 seeded from canonical Page state, old-session closure, no old update replay, and existing realtime/revocation behavior. Lint and typecheck passed. Full restore UI/transaction is still outstanding.

Generation isolation accepted. Review History 2026-12-10 batch 4 covered 8287cb5f. Checked migration 0247 archive immutability and active-state reset, generation-specific room authentication, and the two-provider WebSocket probe confirming archived updates and no stale replay. The desktop/mobile PB-11 reconnect test loads the restored snapshot, verifies a durable editor write in generation 2 and preserves an unsent edit locally without overwriting generation 3, including reload. Verified against Quality #718 on 49c74e89f82b09fe57e6247ea1ed3036cf873e03 (run 50267199371). Acceptance is limited to this task.
<!-- SECTION:NOTES:END -->

