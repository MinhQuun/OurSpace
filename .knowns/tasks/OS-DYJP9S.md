---
id: OS-DYJP9S
title: Stage05.11 — M01 realtime browser editor and durable page sync
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - collaboration
  - browser
  - durability
  - authorization
createdAt: '2026-12-04T03:49:06.223Z'
updatedAt: '2026-12-04T04:09:59.824Z'
timeSpent: 0
parent: OS-P6KX1A
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-23
  - AC-25
  - AC-26
  - AC-33
  - AC-34
  - AC-35
  - AC-36
  - AC-37
  - AC-39
  - D06
  - D07
  - D15
---
# Stage05.11 — M01 realtime browser editor and durable page sync

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Turn the M01 collaboration POC into a real browser editing slice for Photobook Page title and text. Define an authenticated, short-lived, Book/Page-scoped collaboration credential that never exposes the HttpOnly session secret to browser code. Seed the CRDT from the current persisted Page, apply CRDT updates with a durable database acknowledgment before broadcasting, and materialize accepted state into the canonical Page record so reload, duplicate, publish, and Reader paths see the same data. Wire two independent browser sessions to the same Page, including presence and explicit connecting/offline/reconnecting/saving/saved/error feedback. Recheck current Book and Page ACL on each server frame; deny Viewer/Commenter/unshared clients, stop writers after revoke, and make Published Books read-only. Preserve existing non-text Page elements. This is an incremental text-editor slice; do not mark all M01 realtime requirements complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 The browser obtains only a short-lived, Book/Page-scoped collaboration capability after same-origin authenticated authorization; the raw HttpOnly session token is never returned to JavaScript or logged.
- [ ] #2 The collaboration provider seeds from existing Page state and syncs title plus text through Yjs; durable accepted edits materialize to the canonical Page record without replacing unrelated elements or losing edits on refresh.
- [ ] #3 Two independent authenticated browser sessions concurrently edit the same Page. Concurrent text edits converge without lost characters, disjoint title/text edits both persist, and both clients receive the durable acknowledgment only after database persistence.
- [ ] #4 Presence identifies active authorized sessions with role and page context, and the UI distinguishes connecting, offline/reconnecting, saving, saved, and error. Revocation closes or disables editing before another update can persist; Viewer/Commenter/unshared users cannot read Draft CRDT bytes; Published is read-only.
- [ ] #5 Desktop and mobile browser regressions pass against a fresh disposable PostgreSQL database and exercise authenticated two-session collaboration, convergence, reload persistence, connection loss/reconnect feedback, revocation, and denial paths.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-04 first implementation slice: added a ten-minute random Book/Page-scoped WebSocket ticket table and SECURITY DEFINER issue/resolve functions in additive migration 0187; the collaboration server now resolves tickets to the original session hash and rechecks current ACL, and the repository runtime allowlist includes only those two functions. The two-provider PostgreSQL probe now issues scoped tickets and explicitly denies raw session tokens, ticket reuse on another Page, Viewer/Commenter, unauthorized actors, and writes after grant revoke. Focused fresh randomized integration passed 1/1; lint, typecheck, Node syntax checks, Python compilation, and `git diff --check` passed. This is server/POC authentication groundwork only: there is no browser token endpoint or real-time Page editor yet; keep ACs unchecked and task in progress.



Source checkpoint pushed as `96b3afa` (`feat(m01): issue scoped collaboration tickets`) to origin/master; local and remote SHA matched at `96b3afab18e61edeb1ef544081afdba9d4774056`. The migration, POC authentication refactor, DB regression and runtime allowlist are included. Browser/API issuance and canonical Page materialization remain outstanding.



2026-12-04 second implementation slice: added authenticated same-origin POST `/api/photobooks/{bookId}/pages/{pageId}/collaboration` that uses the edit request budget and returns a `no-store` 10-minute scoped ticket from the service. Added service and HTTP tests for hashing, token generation, authentication, edit-budget use, response headers, and cross-site denial. Focused Vitest passed (2 files/24 tests); lint, typecheck and `git diff --check` passed. This endpoint only issues credentials; browser provider integration and canonical Page writes remain open.



Source checkpoint `37af4be9abb3e20e4d703b3f92879d826ff5ff97` (`feat(m01): issue authenticated collaboration tickets`) is pushed to `origin/master`; remote SHA matched. The endpoint is in place, but it is not yet called by the browser and does not start/connect to a collaboration service.

2026-12-04 third implementation slice: added additive migration 0188 with an ACL-checked Draft Page baseline and a transaction that stores each Yjs update while materializing title/body into canonical m01.pages and preserving unrelated JSON elements. Updated the collaboration server to seed deterministic base title/text, rehydrate the CRDT from baseline plus durable updates under a page transaction, and acknowledge only after materialization commits. Expanded the real two-account DB/WebSocket integration to prove concurrent title/body convergence, persisted reload after server restart, canonical Page title/text, sticker preservation, version increments, Viewer/Commenter/unshared denial, and revoke-before-write. Fresh randomized PostgreSQL/WebSocket regression passed 1/1 (87.86ms), Vitest 27 files/121 tests, requirements 18/18, lint, typecheck, and Next production build (103 pages). Source is ready for its own task-sized commit and push; browser provider/presence/mobile E2E are still outstanding; keep ACs unchecked.
<!-- SECTION:NOTES:END -->

