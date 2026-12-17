---
id: OS-M35RJ0
title: Stage05.94 — co-edit every supported canvas text box without lost characters
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:09.584Z'
updatedAt: '2026-12-17T08:14:17.407Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-26
  - M01 UC-05
---
# Stage05.94 — co-edit every supported canvas text box without lost characters

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §8.2 UC05 AC26 covers any supported text box. Current Yjs only materializes page-title/page-text; Advanced submitTextEdit is a whole-string leased PATCH. Extend authoritative collaboration to each stable text element, with concurrent character merge, revocation/generation fencing and personal text undo. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Trace M01 §8.2/UC-05/AC-26 and the existing Yjs document lifecycle, authoritative PostgreSQL persistence, element lease/revocation/generation fences, and per-editor Undo history. 2. Add stable-ID Y.Text collaboration for every supported Advanced canvas text element, persist merged content through an authorization-fenced server command, and keep per-session pending/save feedback truthful without weakening existing element permissions. 3. Preserve independent text Undo/Redo and isolate concurrent text boxes/elements; reject deleted, locked, revoked, stale-generation, or unauthorized targets without leaking text. 4. Add synthetic PostgreSQL/WebSocket tests for two independent sessions, character-level merge, conflict/retry, same-account sessions, revocation/generation loss, deletion, persistence/reconnect, and personal Undo. 5. Add authenticated desktop/mobile E2E; run focused plus full required Stage 05 gates; obtain independent review and exact-source CI before closing. Commit only scoped M01 code/tests and the required report checkpoint; leave M05 and pre-existing CSS edits untouched.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-16 resumed Goal source audit: approved spec UC-M01-05/AC-26 requires concurrent edits of any supported text box without losing accepted characters. Current collaboration-editor.tsx materializes only Y.Text("page-title") and Y.Text("page-text"); advanced-layout-editor.tsx submitTextEdit still sends a whole-string leased mutation for arbitrary canvas text. This confirms the task's described functional gap; no completion claim. Implementing safely requires tracing authoritative persistence/generation/revocation and personal Undo paths, then synthetic DB and desktop/mobile concurrency tests. Docker is currently unavailable.


2026-12-16 resumed verification: Docker and PostgreSQL are running and reachable (local DB container healthy on 127.0.0.1:55432); the earlier environment blocker is resolved. The source gap remains: Yjs materializes only page-title/page-text, while advanced canvas text uses whole-string leased PATCH. Broader P0 implementation and concurrency/revocation/undo tests remain required.



2026-12-17 resumed goal verification: GitHub API confirms local HEAD and `master` at `93ad442dc8abf41c063b360f98e8c67eef91d2e2`; no Quality run exists for that SHA. Rechecked open Stage05 inventory: 114 total, 97 done / 6 todo / 11 in progress (17 open). The code-intelligence index currently returns no symbols; shell search confirms Yjs still materializes only `page-title`/`page-text`, while Advanced `submitTextEdit` persists arbitrary canvas text as a whole-string leased mutation. No implementation or acceptance evidence added in this checkpoint. Exact-source CI is pending; the ego-browser GitHub page showed logged-out state despite the user's report of GitHub login and was handed back for user sign-in.



CI follow-up 2026-12-17: Quality workflow #707 (run `50000908874`) is queued on `b2a1baf65a488ca3e7aadf3d706780f93802292a`. GitHub compare confirms `b2a1baf` adds only Docs/Knows changes over source/test `93ad442dc8abf41c063b360f98e8c67eef91d2e2`; the M01 source and test files are unchanged. CI result remains pending.



Quality run #707 progress (2026-12-17): lint, typecheck, unit, requirements, recovery artifact, repository/dependency audits and build passed on `b2a1baf65a488ca3e7aadf3d706780f93802292a`; `npm run test:db` is in progress. Runtime, Photobook/Diary E2E, sharing, DB runtime and auth gates have not completed. No task acceptance change.



Quality #707 further progress 2026-12-17: general `npm run test:e2e` and database start/migrate/seed passed; `npm run test:db` remains in progress. No acceptance criteria changed.



Quality #707 progress 2026-12-17: `npm run test:db` and `db:runtime` passed; local Storage start is in progress. Photobook/Diary E2E, isolated recovery, sharing, later DB and auth gates have not completed. No acceptance criteria changed.

Quality run #707 (GitHub Actions run 50000908874, dispatched on docs-only master checkpoint b2a1baf; M01 source/test remains 93ad442) progressed: local Storage start passed. Photobook privacy/responsive E2E is now in progress; all earlier listed gates through db:runtime passed. Diary, recovery, sharing, and auth gates remain pending. Do not mark Stage 05 done pending exact-source CI/review and remaining open task scope.

Quality run #707 failed at Photobook privacy/responsive E2E on docs-only SHA b2a1baf (M01 source/test identical to 93ad442). Result: 22 passed, 2 failed, 2 skipped. Desktop and mobile both timed out at e2e/photobooks/books/photobook.spec.ts:2545 waiting for Publish to enable after the private-Page flow; all gates through Storage passed, and later Diary/recovery/sharing/auth gates did not run. This repeats the private-Publish failure from #706; root cause still under investigation. Keep acceptance open.

Follow-up local reproduction on 2026-12-17: old shared `ourspace` DB has changed checksum for migration 0161, so no bypass or reset was attempted. A new synthetic DB `ourspace_stage05_pubdiag_20261217` was created/migrated/seeded. Private-Book test alone passed desktop/mobile 2/2. Full 26-case Photobook group: 21 passed, 3 failed, 2 skipped; desktop Publish passed, mobile failed earlier at canvas-element DELETE 409, and unrelated archive/Trash E2E failed both platforms. This does not explain CI #707's repeated desktop/mobile Publish timeout. Adding gate diagnostics to next source checkpoint; no task AC changed.

2026-12-17 diagnostic follow-up: added only an E2E timeout poll at the private-Publish assertion so the next failure includes Yjs collaboration status/message and page status messages. Focused synthetic DB E2E passes desktop/mobile 2/2 with the poll; `npm run lint` and `npm run typecheck` pass. This is diagnostic test-only code, not a product fix; awaiting commit/push and exact-source CI. No acceptance criteria changed.

Source/test checkpoint 485c0d64bda1877cac67b0dc94694cce05e38905 was committed and pushed to origin/master; GitHub API confirms the exact SHA. It adds only test timeout diagnostics for the private-Publish E2E, preserving the publish gate. Focused synthetic DB test passed desktop/mobile 2/2; lint/typecheck pass. New exact-source GitHub Quality run #708 (50007001902) dispatched via logged-in ego-browser taskspace; setup passed and lint is running. Run #707 had failed the Publish E2E (22 passed, 2 failed, 2 skipped). No implementation AC changed; task remains in progress.

Quality #708 progress on exact M01 source/test SHA 485c0d64bda1877cac67b0dc94694cce05e38905 (latest docs-only master checkpoint 2e81517e6fe0cbdf03ba20bc7fffdf20d0931891): setup, lint, typecheck, unit, requirements, recovery artifact, repository/dependency audit, and npm audit passed. Build is running; general E2E, DB, Photobook/Diary, recovery, sharing and auth remain pending. No acceptance criteria changed.

Quality #708 progressed on source SHA 485c0d64bda1877cac67b0dc94694cce05e38905 (docs-only master checkpoint 4a01d4c): build and general E2E passed, DB start/migrate/seed passed, PostgreSQL integration (`npm run test:db`) is running. Previously recorded lint/typecheck/unit/requirements/recovery artifact/audits all passed. Photobook and later gates remain pending. No task AC changed.
<!-- SECTION:NOTES:END -->

