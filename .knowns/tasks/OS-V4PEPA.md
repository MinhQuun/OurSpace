---
id: OS-V4PEPA
title: Stage05.50 — M01 broadcast durable Page changes to active collaborators
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - collaboration
  - canvas
  - authorization
  - desktop
  - mobile
createdAt: '2026-12-08T13:38:40.353Z'
updatedAt: '2026-12-12T04:15:09.855Z'
completedAt: '2026-12-12T04:15:09.855Z'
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
---
# Stage05.50 — M01 broadcast durable Page changes to active collaborators

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Extend the authenticated Photobook collaboration room so edits already committed through version-fenced Page APIs notify other active authorized sessions, which reload canonical Page state. This closes a bounded real-time slice for saved object/layout/page content updates; do not claim unsaved drag coordination, per-property CRDT merging, or all M01 realtime P0 complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 PostgreSQL emits a transactional notification only after a canonical Page row mutation commits; payload contains only Book/Page identifiers and is sent to the corresponding active collaboration room.
- [x] #2 The collaboration service rechecks current ACL for every connected recipient before broadcasting a stateless Page-changed event; revoked sessions are closed and receive no event.
- [x] #3 Authorized browser sessions reload the canonical Page through the existing authenticated no-store API after a Page-changed event and show the committed object state without replacing pending local edits.
- [x] #4 Two authenticated sessions verify a version-fenced canvas mutation appears in the peer session after commit; Viewer/unshared/revoked users receive neither event nor Page data.
- [x] #5 Desktop and mobile Photobook E2E cover peer refresh and existing text collaboration, with lint, typecheck, build, relevant DB/WebSocket tests passing.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Add an additive migration with a compact AFTER UPDATE trigger that emits transactional Page-change notifications for changed canonical rows. 2. Add a reconnect-safe PostgreSQL LISTEN bridge in the Hocuspocus service; resolve the room from IDs, recheck each recipient's ACL, and send a stateless invalidation only after DB commit. 3. Handle the event in the browser editor by reloading canonical authorized state, without touching Yjs pending updates. 4. Add DB/WebSocket and desktop/mobile regression coverage. 5. Run relevant validation, inspect the full diff for secrets/unrelated files, commit task-sized, push origin/master, verify CI/remote hash, update Build Report, and re-read all current review findings.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-08: Implementation in progress in the worktree: transactional PostgreSQL Page notification, authorized Hocuspocus room invalidation, client refresh and a draft guard. Added DB/WebSocket and peer canvas E2E assertions. Local lint, typecheck and production build pass; full fresh-database integration suite is still running (session 4857). This slice has not yet passed integration/E2E, has not been committed or pushed, and requires review of reconnect, draft preservation and revocation races before acceptance. Do not mark any AC complete yet.

2026-12-08: Local targeted fresh-PostgreSQL/WebSocket regression passed after adding transactional commit/rollback notification and revoked-recipient checks. Targeted authenticated two-session Playwright passed 2/2 desktop/mobile against isolated ourspace_codex_test, including peer layout update, preservation of an unsaved local canvas draft, existing text convergence/reconnect/undo and revoke. Lint, typecheck and production build (108 routes) passed. Notification bridge resubscribes after a database listener failure and invalidates active authorized rooms; independent forced-listener-disconnect coverage remains a follow-up. Full test:db continues in session 4857; this bounded slice does not complete M01 realtime P0.

Individual acceptance2026-12-12. AC1 inspected0229 pg_notify AFTER UPDATE transaction and compact Book/Page identifiers. AC2 inspected broadcastPageChange recipient authorizeSession generation/ACL recheck and close4403 before stateless broadcast. AC3 checked current guarded loadBook pre-request/pre-replacement deferral and authenticated no-store projection. AC4/5 mapped current two-account desktop/mobile durable-canvas refresh, unsaved-draft preservation and revoke scenario plus collaboration probe commit/rollback, other-Book isolation, denied sessions and forced listener termination/reconnect. These pass in fullM01 22/22 on084e444 and PostgreSQL104/104/CI689; source independently reviewed througha35a17a and later through409cfdc. Earlier note's listener-disconnect follow-up is now explicitly covered by pg_terminate_backend regression. Five scoped criteria accepted; final Stage05 source gates remain open.
<!-- SECTION:NOTES:END -->

