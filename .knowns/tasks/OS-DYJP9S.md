---
id: OS-DYJP9S
title: Stage05.11 — M01 realtime browser editor and durable page sync
status: done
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
updatedAt: '2026-12-07T02:39:58.743Z'
completedAt: '2026-12-05T08:01:10.380Z'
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
- [x] #1 The browser obtains only a short-lived, Book/Page-scoped collaboration capability after same-origin authenticated authorization; the raw HttpOnly session token is never returned to JavaScript or logged.
- [x] #2 The collaboration provider seeds from existing Page state and syncs title plus text through Yjs; durable accepted edits materialize to the canonical Page record without replacing unrelated elements or losing edits on refresh.
- [x] #3 Two independent authenticated browser sessions concurrently edit the same Page. Concurrent text edits converge without lost characters, disjoint title/text edits both persist, and both clients receive the durable acknowledgment only after database persistence.
- [x] #4 Presence identifies active authorized sessions with role and page context, and the UI distinguishes connecting, offline/reconnecting, saving, saved, and error. Revocation closes or disables editing before another update can persist; Viewer/Commenter/unshared users cannot read Draft CRDT bytes; Published is read-only.
- [x] #5 Desktop and mobile browser regressions pass against a fresh disposable PostgreSQL database and exercise authenticated two-session collaboration, convergence, reload persistence, connection loss/reconnect feedback, revocation, and denial paths.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-04 first implementation slice: added a ten-minute random Book/Page-scoped WebSocket ticket table and SECURITY DEFINER issue/resolve functions in additive migration 0187; the collaboration server now resolves tickets to the original session hash and rechecks current ACL, and the repository runtime allowlist includes only those two functions. The two-provider PostgreSQL probe now issues scoped tickets and explicitly denies raw session tokens, ticket reuse on another Page, Viewer/Commenter, unauthorized actors, and writes after grant revoke. Focused fresh randomized integration passed 1/1; lint, typecheck, Node syntax checks, Python compilation, and `git diff --check` passed. This is server/POC authentication groundwork only: there is no browser token endpoint or real-time Page editor yet; keep ACs unchecked and task in progress.



Source checkpoint pushed as `96b3afa` (`feat(m01): issue scoped collaboration tickets`) to origin/master; local and remote SHA matched at `96b3afab18e61edeb1ef544081afdba9d4774056`. The migration, POC authentication refactor, DB regression and runtime allowlist are included. Browser/API issuance and canonical Page materialization remain outstanding.



2026-12-04 second implementation slice: added authenticated same-origin POST `/api/photobooks/{bookId}/pages/{pageId}/collaboration` that uses the edit request budget and returns a `no-store` 10-minute scoped ticket from the service. Added service and HTTP tests for hashing, token generation, authentication, edit-budget use, response headers, and cross-site denial. Focused Vitest passed (2 files/24 tests); lint, typecheck and `git diff --check` passed. This endpoint only issues credentials; browser provider integration and canonical Page writes remain open.



Source checkpoint `37af4be9abb3e20e4d703b3f92879d826ff5ff97` (`feat(m01): issue authenticated collaboration tickets`) is pushed to `origin/master`; remote SHA matched. The endpoint is in place, but it is not yet called by the browser and does not start/connect to a collaboration service.

2026-12-04 third implementation slice: added additive migration 0188 with an ACL-checked Draft Page baseline and a transaction that stores each Yjs update while materializing title/body into canonical m01.pages and preserving unrelated JSON elements. Updated the collaboration server to seed deterministic base title/text, rehydrate the CRDT from baseline plus durable updates under a page transaction, and acknowledge only after materialization commits. Expanded the real two-account DB/WebSocket integration to prove concurrent title/body convergence, persisted reload after server restart, canonical Page title/text, sticker preservation, version increments, Viewer/Commenter/unshared denial, and revoke-before-write. Fresh randomized PostgreSQL/WebSocket regression passed 1/1 (87.86ms), Vitest 27 files/121 tests, requirements 18/18, lint, typecheck, and Next production build (103 pages). Source is ready for its own task-sized commit and push; browser provider/presence/mobile E2E are still outstanding; keep ACs unchecked.



2026-12-04 correction after CI run 47287360480: the full database suite failed in the M01 WebSocket probe at onLoadDocument. authorizeSession returns ACL columns only, but the caller had destructured sessionHash from that result and consequently queried with undefined. The server now retains sessionHash from authenticated Hocuspocus context and calls authorizeSession only as an ACL check in both onLoadDocument and beforeHandleMessage. Fix commit acf13f6cf573214d98d006b582a67152a0f35823 is pushed to origin/master. Local Node syntax, lint, typecheck, Vitest 27 files/121 tests, requirements 18/18, and diff check pass. Full CI run 47288543870 is in progress; task ACs remain unchecked until DB/WebSocket and desktop/mobile browser CI complete.



2026-12-04 browser CI follow-up: run 47288543870 passed the full PostgreSQL/WebSocket integration after the sessionHash fix. Photobook desktop/mobile E2E reached and passed realtime connect, cross-session sync, durable canonical title/body, and presence, then failed only because node-postgres exposes page.version as a string while the assertion expected a number. The E2E assertion now converts with Number(...); commit b813690bcc5d9ac452b1d42a75051918a0c3c8ee is pushed to origin/master. Local lint and typecheck pass. New full workflow run 47290330129 is queued; keep all ACs unchecked pending its desktop/mobile E2E and remaining workflow gates.



2026-12-04 CI verification complete: GitHub Actions run 47290330129 for source b813690bcc5d9ac452b1d42a75051918a0c3c8ee completed success. Lint, typecheck, unit, requirements, full-history repository audit, production npm audit, build, default E2E, PostgreSQL/WebSocket integration, runtime/Storage, Photobook privacy/responsive desktop+mobile E2E, database, auth environment, auth and auth HTTP all passed. The browser assertion now compares Number(canonical.version); CI confirms realtime sync, durability, presence, revoke denial and responsive privacy flows. Build Report checkpoint Stage 05.11.7 records this. Keep ACs unchecked pending criterion-by-criterion review and remaining reconnect/status coverage; M01 P0 and Goal are incomplete.



2026-12-04 fourth implementation slice: added a desktop/mobile E2E transport regression using Playwright routeWebSocket. The Owner session connects to the real CI Hocuspocus server, the test closes that live WebSocket with a network interruption, asserts the accessible offline/reconnecting state, and waits for automatic reconnect and durable `saved` status before continuing two-session sync/revoke assertions. Commit 10269a10bf24b850861247fcf34298a7f531838f is pushed to origin/master; local lint, typecheck, Vitest 27 files/121 tests, requirements 18/18, production build 103 pages and diff check pass. Local DB E2E is unavailable because Docker Engine is missing; GitHub run 47292729554 is pending. Keep all ACs unchecked pending desktop/mobile CI and criterion-by-criterion verification.

2026-12-04 review-finding remediation: collaboration `beforeHandleMessage` now reauthorizes all connected recipients and closes revoked/expired sessions before the current update is broadcast; the browser editor tracks local Yjs update SHA-256 hashes and reports Saved only after matching durable acknowledgements. TypeScript diagnostics are clear. No DB/browser regression was run, and the remaining task acceptance criteria stay unchecked.



2026-12-04 review-finding follow-up: the editor reconciles local Yjs update SHA-256 hashes with matching durable-update acknowledgements and buffers acknowledgements that arrive before local hashing completes. Added a two-edit Playwright regression that holds the earlier durable ACK, persists a newer edit, releases the earlier ACK and asserts the editor remains saving until the newest ACK. The regression is wired into the existing desktop/mobile Photobook workflow but could not be verified locally because the persistent ourspace DB is at migration 0184 and db:migrate stops on the existing 0161 checksum drift. `npm run lint` and `npm run typecheck` pass. Keep ACs unchecked and task in progress until the updated CI E2E run completes.

2026-12-05: GitHub Quality run 47453909872 passed on commit 5bccf7a, including the Photobook two-session delayed-ACK regression. Findings REV-0026 is now VERIFIED_FIXED; broader realtime collaboration acceptance criteria keep this task in progress.



2026-12-05 fifth implementation slice: extended the two-session browser E2E to hold both clients' outbound WebSocket frames, apply different suffix edits to the same initial text while disconnected from each other, then deliver both Yjs updates to the live collaboration server. Assertions require both suffix characters in the same converged value on both browser inputs and canonical PostgreSQL, plus durable `saved` state on both clients. Source commit e3c6e5950370537ab1970eac5a8ce6012f567f0d is pushed to origin/master. Local lint, typecheck, Vitest 27 files/123 tests, requirements 18/18, production build 103 pages, and diff check pass. The DB-seeded browser test was not run locally because the persistent DB has historical migration checksum drift; wait for CI on this exact source commit. Keep all acceptance criteria unchecked until CI verifies the full reconnect/durable-ack/revocation/desktop-mobile flow.



2026-12-05 follow-up: added a separate deterministic concurrency window where Owner changes Page title while Editor changes text with client→server frames held until both local edits exist. After release, E2E checks both fields converge in both browser sessions and the canonical PostgreSQL row before both show `saved`. Source commit edfcfa11732162dac3f4339205261ccb98ebe0f6 is pushed to origin/master. Local lint, typecheck, Vitest 27 files/123 tests, requirements 18/18, production build 103 pages and diff check pass. Keep ACs unchecked pending current-HEAD desktop/mobile CI for both text convergence and disjoint-field edits.



2026-12-05 current-HEAD CI verification: GitHub Quality run 47488325633 (run 493) succeeded for exact HEAD 1211ac037e91d6be7dad7b28be8c2c9a31529f45. Its Photobook Playwright matrix ran 6 cases: 4 passed across desktop/mobile; the two skipped cases were the conditional failure-propagation probe, separately enabled and verified by the workflow guard. The collaboration test covers same-text convergence, concurrent disjoint title/text edits, canonical PostgreSQL persistence, durable ACK, reconnect, reload, presence, and revoke denial. All five task ACs are checked; status moved to in-review. M01 realtime P0 remains incomplete beyond this text-edit slice.

Closed this scoped browser text-editor slice after CI. GitHub Quality run 493 (47488325633) passed its exact source HEAD and verified same-text convergence, disjoint title/text edits, database durability, matching durable ACK, reconnect, reload persistence, presence and revocation across desktop/mobile. Later Quality run 496 (47495572501) passed all 34 steps including full DB/runtime/Storage/database, Photobook desktop/mobile, auth and auth-HTTP on source HEAD 77b2ef8, which retains the same realtime source. This closes only the defined text-edit slice; broader M01 realtime requirements and Stage05 remain incomplete.

2026-12-07 follow-up: the browser CI fix converting node-postgres `version` to Number is validated by Quality gates run 47290330129 on commit b813690bcc5d9ac452b1d42a75051918a0c3c8ee. All workflow steps completed successfully, including Playwright E2E, database, Storage, and Auth suites. The broader realtime task remains in progress.
<!-- SECTION:NOTES:END -->

