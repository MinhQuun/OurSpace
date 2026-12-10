---
id: OS-R5XMH6
title: Stage05.69c — add ephemeral Book-presence WebSocket channel
status: todo
priority: high
labels:
  - stage05
  - m01
  - p0
  - presence
  - realtime
  - authorization
  - m10
createdAt: '2026-12-10T05:37:25.444Z'
updatedAt: '2026-12-10T05:37:25.444Z'
timeSpent: 0
parent: OS-860E0F
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.1
  - M01 §8.3
  - AC-23
  - AC-24
  - AC-36
---
# Stage05.69c — add ephemeral Book-presence WebSocket channel

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add a dedicated Hocuspocus channel for the session-bound Book-presence ticket. It must remain ephemeral and read-only, refresh Page intent via stateless messages, authorize current Book/Page visibility per recipient, and deliver M10-safe identity/current Page projections to each connected tab.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Extend document naming/auth to separate the Book presence room from Page-generation edit rooms. 2. Load an empty in-memory document for the room, reject Yjs content writes, and add authenticated stateless page-intent messages. 3. Validate target session and Page through the ticket and projection functions; on connect/page/disconnect broadcast a per-recipient roster with no actor IDs or private metadata. 4. Test two accounts, same-account tabs, cross-Page updates, revocation and no persistence over real PostgreSQL/WebSocket transport. 5. Run node/unit/DB/browser checks, audit changes, update report and commit/push.
<!-- SECTION:PLAN:END -->

