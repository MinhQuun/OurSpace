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
updatedAt: '2026-12-18T01:51:32.368Z'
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

Quality #708 has now passed build, general E2E, database start/migrations/seed, the full PostgreSQL integration suite, and db:runtime on exact source SHA 485c0d64bda1877cac67b0dc94694cce05e38905. Local Storage startup is currently in progress; Photobook/Diary/recovery/sharing/auth E2E gates remain pending. Latest docs-only master checkpoint before this update is da61bbf. No task AC changed.

Quality #708 further passed build, general E2E, DB start/migrate/seed, full PostgreSQL integration, db:runtime, local Storage startup, and the failure-propagation probe on exact source SHA 485c0d64bda1877cac67b0dc94694cce05e38905. Photobook privacy/responsive E2E is currently running; Diary, recovery, sharing, later DB and auth gates remain pending. No acceptance criteria changed; task remains open.

Quality #708 failed on exact source SHA 485c0d64bda1877cac67b0dc94694cce05e38905 during Photobook privacy/responsive E2E: 23 passed, 1 failed, 2 skipped. Only mobile failed, at the private-Book Publish-enabled assertion; desktop passed that flow. The diagnostic poll still reported only enabled=false in Playwright's matcher output, so the collaboration/save root cause remains unknown. All gates through Storage and the failure-propagation probe passed; Diary, recovery, sharing, later DB and auth gates did not run. No acceptance criteria changed; keep task open.

Follow-up local diagnosis on 2026-12-17 using fresh synthetic `ourspace_stage05_pubdiag_20261217`: the mobile Publish timeout is intermittent. On a failed repeat, final state was `enabled:false`, own collaboration status `saved`/`Đã lưu`, and a status message said a collaborator still had unsaved changes. The E2E now logs the last presence participant list too, to identify the stale/pending peer. Across two 3-repeat runs, 5/6 executions passed the Publish flow and one failed; one additional run failed earlier at Canvas delete with HTTP 409. Lint/typecheck pass after the diagnostic update. The strict publish rule remains unchanged; task stays in progress pending source root cause, review, and final CI.

Correction to the previous rerun count: across two 3-repeat runs, 3/6 full executions passed; 1/6 reached Publish and failed on the remote-pending gate; 2/6 failed earlier at Canvas DELETE HTTP 409. Thus 3/4 executions that reached the Publish assertion passed. (The earlier note overstated full-flow passes.)

Further local mobile rerun on 2026-12-17 with participant logging (`--repeat-each=5`): 3/5 full runs passed; 2/5 failed earlier when Canvas DELETE returned 409; none reached/fail the Publish assertion. The remote-pending diagnostic did not reoccur in these five attempts, so the participant list has not yet been captured. All test data remained in the synthetic `ourspace_stage05_pubdiag_20261217` database.

Further verification on 2026-12-17: the mobile private-Book scenario passed 5/5 sequential repeats after adding presence-participant logging. The success logs showed one live owner plus three disconnected participants, all with `Mất kết nối; lần cuối đã lưu`; Publish was enabled. This does not reproduce CI's pending collaborator, but the failure branch now logs the exact participant names/page/connection state when it returns. No product behavior changed.

Source/test diagnostic checkpoint `4876238` (`test(m01): log publish presence diagnostics`) was committed and pushed to `origin/master` on 2026-12-17. It extends only the private-Book Publish E2E diagnostics: captures the last presence participant list on failure and logs full gate state on pass, preserving the `enabled:true` assertion and all product behavior. Focused mobile scenario passed 5/5 on fresh synthetic `ourspace_stage05_pubdiag_20261217`; each pass listed three disconnected participants, all last saved. `npm run lint`, `npm run typecheck`, and `git diff --check` passed. Exact-source Quality CI on `4876238` is pending; earlier #708 failed on predecessor `485c0d6`. Task remains in-progress; no AC closure.



Exact-source diagnostic checkpoint: commit `4876238af38b405e30aaf2e05db69a3be8234859` is pushed to `master`; Quality run #709 (`50014616358`) is running on this exact SHA. Added only E2E diagnostics for the Publish enabled state, collaboration status/message, participant presence, and page status; acceptance behavior is unchanged. Prior #708 failed mobile Publish with 23 passed, 1 failed, 2 skipped. Do not close AC; full CI, real co-edit implementation, and independent review remain open.



Quality #709 progress update: on exact source `4876238af38b405e30aaf2e05db69a3be8234859`, setup through general E2E passed (lint, typecheck, unit, requirements, build and audit gates included); DB start is currently running. Photobook/Diary and later exact-source acceptance gates have not completed.



Quality #709 exact-source CI milestone: run `50014616358` on source/test SHA `4876238af38b405e30aaf2e05db69a3be8234859` passed lint, typecheck, unit, requirements, recovery artifact, audits, build, general E2E, DB setup/migration/seed, PostgreSQL integration (`npm run test:db`), and `db:runtime`. Storage startup is in progress. Task acceptance stays open pending its remaining focused evidence/review and final exact-source CI result.



Quality #709 update: Storage startup and failure-propagation probe passed on exact source/test SHA `4876238af38b405e30aaf2e05db69a3be8234859`; Photobook privacy/responsive E2E is now running. No task acceptance was closed at this interim gate.



Quality #709 final result (run `50014616358`, exact source/test `4876238af38b405e30aaf2e05db69a3be8234859`): setup through Storage/failure-propagation passed, including 49 unit files/275 tests and PostgreSQL integration. Photobook E2E failed 22 passed/2 failed/2 skipped: desktop Canvas DELETE expected 200 but received 409; mobile Publish remained disabled because disconnected presence session 2 reported unsaved changes while sessions 3 and 4 were last saved. Diary, recovery, sharing, later DB and auth gates were skipped. Local synthetic DB repeat passed 5/5. No AC was closed; synchronize/reproduce the E2E state before deciding whether product behavior needs change.

Exact-source checkpoint 2026-12-17: source/test commit `8d6bb3984927303d20e8f9c5aff238dc7f92c23b` is pushed and remote verified. Quality #710 (`50020422345`) was manually dispatched from the authorized Stage 05 taskspace; GitHub API confirms workflow_dispatch, branch master, and exact head_sha. At note update, setup/checkout/toolchain/install passed and lint was running. No AC closed; CI and independent review remain pending.

Quality #710 progress update: exact source remains `8d6bb3984927303d20e8f9c5aff238dc7f92c23b`. GitHub jobs API now shows setup, checkout, toolchain/install, lint, typecheck, unit, requirements, recovery artifact, repository/dependency audit, and npm audit passed; production build is in progress. No AC closed; exact-source downstream gates and independent review remain pending.

Quality #710 progress update: exact source `8d6bb3984927303d20e8f9c5aff238dc7f92c23b`. GitHub jobs API confirms lint, typecheck, unit, requirements, recovery artifact, repository/dependency audit, npm audit, build, Playwright install, general E2E, DB start/migrate/seed passed. PostgreSQL integration (`npm run test:db`) is running; later M01-specific gates are pending. No AC closed.

Quality #710 progress update: exact source `8d6bb3984927303d20e8f9c5aff238dc7f92c23b`. PostgreSQL integration (`npm run test:db`) has now passed after all previous setup, lint, typecheck, unit, requirements, audit, build, general E2E and migration/seed gates passed. `db:runtime` is in progress; Storage, failure-propagation, Photobook/Diary, recovery, sharing and auth gates remain pending. No AC closed.

Quality #710 progress update: exact source `8d6bb3984927303d20e8f9c5aff238dc7f92c23b`. PostgreSQL integration, db:runtime, local Storage startup, and Photobook failure-propagation probe have passed. Photobook privacy/responsive E2E is in progress; Diary, recovery, sharing, later database and auth gates remain pending. No AC closed.


2026-12-17 quality checkpoint: exact-source CI #710 (run 50020422345) passed Photobook privacy/responsive E2E after the previously recorded DB/runtime, Storage, and failure-propagation gates. Diary privacy/conflict-safe responsive E2E is now running. Task acceptance criteria/status remain unchanged; Stage 05 is not DONE.


2026-12-17 quality checkpoint: exact-source CI #710 also passed Diary privacy/conflict-safe responsive E2E, isolated M01 database/asset recovery, Photobook sharing, test:database, auth:start, test:auth-env, and test:auth. test:auth-http is running. Acceptance criteria and task status remain unchanged; Stage 05 is not DONE.


2026-12-17 final CI checkpoint: Quality workflow #710 completed SUCCESS on exact source/test SHA 8d6bb3984927303d20e8f9c5aff238dc7f92c23b (workflow_dispatch, run 50020422345). All setup, lint/typecheck/unit/requirements/audits/build, general E2E, full PostgreSQL, Photobook and Diary privacy/responsive E2E, isolated M01 recovery, sharing, database/auth tests, and cleanup steps passed. No task AC or task status changed; broader Stage 05 P0 remains open.

`OS-M35RJ0` backend on local changes over `84a6a24` (migration 0272). `python scripts/integration_db.py` passed `MigrationIntegrationTests.test_m01_collaboration_generation_fence` and `MigrationIntegrationTests.test_m01_yjs_collaboration_websocket_durability_and_revocation` (2/2, disposable PostgreSQL). The latter verified concurrent prefix/suffix edits, duplicate replay, per-user undo, stale epoch and wrong-target rejection and restart recovery. Browser integration and new-source review/CI remain open.



Local M01.94 verification checkpoint (2026-12-17, synthetic DB only): added migration 0273 to enforce the collaboration text-length bound, applied it to `ourspace_stage05_canvas_20261217_01`, and reran `MigrationIntegrationTests.test_m01_yjs_collaboration_websocket_durability_and_revocation` plus `MigrationIntegrationTests.test_m01_collaboration_generation_fence` (2/2 PASS). Authenticated two-session browser E2E on the same synthetic database passed desktop and mobile (2/2); it covers concurrent canvas-text inserts/merge, persistence, per-session Undo/Redo, and write rejection after grant revocation. AC-40 also passed 40/40 samples within two seconds (p95 205.24ms desktop, 223.47ms mobile in local loopback). Initial sandboxed migration attempt was denied Docker pipe access; the approved elevated retry applied successfully. This is local evidence only: implementation remains uncommitted at this checkpoint, exact-source Quality CI and independent review are pending, and task status/acceptance remains open.


Verification addendum: `npm run lint`, `npm run typecheck`, and `git diff --check` also passed on the same working tree after the desktop/mobile E2E.



Source/test commit `dea02042de909fba7743f5977e18fa58858d9f4a` was created locally on 2026-12-18 with scoped M01 code, E2E and report/Knows checkpoint. It is not pushed yet. Quality #710 is a predecessor SHA only; no exact-source workflow run/status exists for `dea02042`. Independent review and final acceptance remain pending; task stays in-progress.



Push and exact-source CI checkpoint (2026-12-18): `origin/master` verified at `dd62baeceddbb9269b102b5771eac3b8d44f9a44`. Source/test commit `dea02042de909fba7743f5977e18fa58858d9f4a` is pushed; following `dd62bae` changes only Docs/Knows, so source/tests are identical. Quality #711 (`50202063706`) was manually dispatched through the authorized ego-browser taskspace on `master` at `dd62bae`; GitHub page confirms `workflow_dispatch`, exact head commit and status in progress. Independent review and CI completion remain pending; task status is unchanged.



Post-dispatch report checkpoint: Docs and Knowns now record that Quality #711 (run `50202063706`) is in progress on docs-only `dd62bae`, whose source/test tree is unchanged from `dea02042`; `dd62bae` was verified as remote master at dispatch. Exact-source CI result and independent review are still pending; no acceptance/status closure.



Negative-gate probe follow-up (2026-12-18, local synthetic DB): extended photobook_collaboration_probe.mjs to assert that locked and deleted canvas text elements are denied, the element reopens with a fresh Yjs epoch after unlock/restore, and updates over 10,000 characters are rejected without changing canonical text. MigrationIntegrationTests.test_m01_yjs_collaboration_websocket_durability_and_revocation passed 1/1; probe output confirms all three deny cases plus existing revocation/generation checks. npm run lint passed. This probe change is currently uncommitted and is not part of Quality #711's checked-out source/test SHA; it requires its own scoped commit and exact-source CI. Task remains in progress.



Follow-up test/report commit 1aed3a142db54980eed3fd7a77d2832d0c24c803 was created locally on 2026-12-18. It adds locked/deleted/oversized canvas text denial and restore-epoch assertions, plus updated Docs/Knows evidence. It is not pushed; Quality #711 predates this test change and does not cover it. New exact-source CI and independent review remain pending; task stays in progress.
<!-- SECTION:NOTES:END -->

