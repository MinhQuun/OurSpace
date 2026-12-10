---
id: OS-R5XMH6
title: Stage05.69c — add ephemeral Book-presence WebSocket channel
status: done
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
updatedAt: '2026-12-10T06:24:33.100Z'
completedAt: '2026-12-10T06:22:33.516Z'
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
- [x] #1 Presence uses a separate session-ticket-authenticated Book room, loads an empty in-memory document, and rejects persisted Yjs content writes.
- [x] #2 Page intent and per-recipient roster projections recheck live session, Book and Page access; display names honor M10 profile-field grants, and payloads omit actor/session/Page identifiers.
- [x] #3 Connect, Page navigation, disconnect, Page-list/label changes, Page privacy changes, and authorization revocation refresh the current roster or close unauthorized sessions without polling.
- [x] #4 Fresh PostgreSQL/WebSocket integration verifies same-account tabs, cross-Page presence, private Page filtering, profile/Book revocation, disconnect cleanup, and zero persistence; authenticated desktop/mobile UI E2E plus lint, typecheck, unit, requirements, and build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Extend document naming/auth to separate the Book presence room from Page-generation edit rooms. 2. Load an empty in-memory document for the room, reject Yjs content writes, and add authenticated stateless page-intent messages. 3. Validate target session and Page through the ticket and projection functions; on connect/page/disconnect broadcast a per-recipient roster with no actor IDs or private metadata. 4. Test two accounts, same-account tabs, cross-Page updates, revocation and no persistence over real PostgreSQL/WebSocket transport. 5. Run node/unit/DB/browser checks, audit changes, update report and commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented the dedicated in-memory Hocuspocus room and accessible M10-safe participant UI. Migration 0252 emits access-change invalidations for Book/resource grants, profile grants, sessions, accounts, Couple Space state and Page privacy changes. The randomized PostgreSQL/WebSocket test passes same-account tabs, cross-Page intent, private Page projection, M10 profile grant revocation, Book grant revocation, explicit tab disconnect cleanup, and zero rows persisted in photobook_collaboration_updates. Authenticated two-account Photobook editor E2E passed desktop and Pixel 7 mobile (2/2). Focused Photobook module/server tests pass 94/94; lint, typecheck, requirements 18/18 and production build (109 routes) pass. Commit c1b60de3487408bf77c9988cb4a6e06011cbb1b8 was pushed to origin/master and the remote SHA matched. Synthetic DB was dropped; no production service or credential was used.
<!-- SECTION:NOTES:END -->

