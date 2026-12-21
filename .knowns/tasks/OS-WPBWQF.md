---
id: OS-WPBWQF
title: Stage05.93 — support image pattern backgrounds and sticker replacement
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:06.668Z'
updatedAt: '2026-12-21T01:24:42.196Z'
completedAt: '2026-12-21T01:24:42.196Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §6.4
  - M01 PB-07
---
# Stage05.93 — support image pattern backgrounds and sticker replacement

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §6.4/PB-07 requires color/image/pattern background choices and replacing a sticker selection. Current background only accepts color and stickers only insert/delete. Implement in-place sticker replacement and real asset-authorized background choices consistently through edit/read/export/history. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Background choices accept only color, allowlisted image/pattern variants, and reset; sticker replacement updates one selected sticker in place while preserving identity and layout.
- [x] #2 Background image reads enforce current media ACL in draft, published, PDF, publication history, and draft revision history; publish/restore reject unavailable audience assets and restore rebuilds active media usage links.
- [x] #3 Database coverage verifies allow/deny, versioning/idempotent retry after source ACL loss, publication, history projection, and restore usage links; authenticated desktop and mobile E2E verifies saved sticker/background behavior and rendered editor/PDF backgrounds.
- [x] #4 Task remains open until independent review and exact-source quality CI both approve the final commit.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Map current page background, asset authorization, sticker insert/delete, version history, reader/export projections, and tests against M01 §6.4/PB-07. 2. Define backward-compatible persisted contracts for color/image/pattern backgrounds and selected-sticker replacement, including authorization, optimistic concurrency, idempotency, and read/export behavior. 3. Implement DB/API/UI and migration changes in the M01 module, leaving all pre-existing M05/user files untouched. 4. Add meaningful allow/deny integration coverage and authenticated desktop/mobile E2E on synthetic data. 5. Run lint, typecheck, build and targeted DB/E2E validation; obtain independent source review and exact-source CI evidence. 6. Update the Stage05 evidence report and close this task only after all acceptance evidence is verified.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Starting after Docker status was independently confirmed running (Engine 29.10.1; DB/Auth/Storage healthy). Initial sandbox Docker API call was permission-denied; approved read-only host check confirmed the engine is healthy.

Review follow-up: 0270 now filters image backgrounds in draft/published and draft revision projections, validates publication/restore audience access. 0271 filters historical publication reads and rebuilds active background media usage links during both publication and draft-revision restore. Synthetic PostgreSQL integration covers no-access projection, publication deny/allow, restore usage link, history filtering after media deletion, and replay after can_read_resource=false. Authenticated editor/PDF canvas desktop+mobile E2E passes 2/2. Independent review and final exact-source CI still pending.



2026-12-17 exact-source CI dispatch: Quality run #706 (run ID 49993038790) was dispatched from verified master source f852ace5adaf6a9407c03ec7671b9719766781eb. Latest GitHub check shows the verify job is in progress at npm run test:db after lint, typecheck, unit, requirements, build, general E2E, and migration/seed gates passed. Prior run #705 failed on ancestor 113535c in the Photobook publish-enabled assertion on desktop/mobile; it is not exact-source evidence and does not by itself establish a defect on f852ace. Independent review remains pending; do not close this task.



2026-12-17 exact-source CI #706 (run 49993038790 on f852ace5adaf6a9407c03ec7671b9719766781eb) failed after all gates through db:runtime passed. Photobook E2E had 20 passed/4 failed/2 skipped: desktop+mobile Publish stayed disabled after making a Page private; desktop+mobile network interruption did not show offline after the test closed its last observed WebSocket. Investigated the latter: the route handler intercepted both presence and page-collaboration sockets but stored whichever connected last, so the test could close the presence socket. Updated the scoped E2E to track the Yjs document name and close only the owner's page-collaboration socket. Focused desktop and mobile collaboration interruption tests now pass locally. The focused private-Publish desktop test also passes locally; its CI failure remains unreproduced/root cause unconfirmed. Local shared DB migration is blocked by historical checksum drift at 0161_m02_media_export_requests.sql; did not reset it. Created isolated ourspace_stage05_check_20261217, migrated/seeded/provisioned it, and ran focused E2E against that DB. Final exact-source Quality CI and independent review are still required.



CI follow-up 2026-12-17: Quality run #707 (`50000908874`) is queued on documentation checkpoint `b2a1baf65a488ca3e7aadf3d706780f93802292a`. GitHub compare confirms only Docs/Knows files differ from source/test commit `93ad442dc8abf41c063b360f98e8c67eef91d2e2`; the tested M01 source/test bytes are unchanged. Exact-source-code CI result and independent review remain pending; task remains in progress.



Quality run #707 progress (2026-12-17): lint, typecheck, unit, requirements, recovery artifact, repository/dependency audits and build passed on docs-only-over-source checkpoint `b2a1baf65a488ca3e7aadf3d706780f93802292a`; GitHub compare confirms M01 source/test unchanged from `93ad442dc8abf41c063b360f98e8c67eef91d2e2`. `npm run test:db` is in progress; Photobook/Diary E2E, later DB and auth gates remain pending. Do not close before final CI and independent review.



Quality #707 further progress 2026-12-17: general `npm run test:e2e` and database start/migrate/seed passed; `npm run test:db` remains in progress. Photobook/Diary E2E and later gates have not started; no task closure.



Quality #707 progress 2026-12-17: `npm run test:db` and `db:runtime` passed; local Storage start is in progress. Photobook/Diary E2E, isolated recovery, sharing, later DB and auth gates remain pending. No task closure.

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



Exact-source diagnostic checkpoint: commit `4876238af38b405e30aaf2e05db69a3be8234859` is pushed to `master`; Quality run #709 (`50014616358`) is running on this exact SHA. The commit adds only Publish-gate E2E diagnostics and does not change background/sticker source or close this task. Prior #708 failed earlier at the Photobook Publish gate, so its later Diary/recovery/sharing/database/auth gates did not run. Background/sticker acceptance and independent review remain open.



Quality #709 progress update: on exact source `4876238af38b405e30aaf2e05db69a3be8234859`, setup through general E2E passed; database start is currently running. Photobook/Diary and later exact-source acceptance gates have not completed.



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



2026-12-18 current-source revalidation on `36bcf1b4e65fc916534a52997d66f4160ccd8953`: `python -m unittest discover -s scripts -p integration_db.py -k photobook_image_pattern_backgrounds_and_sticker_replacement_are_authorized -v` passed 1/1 on fresh synthetic PostgreSQL, including denied background asset, unavailable sticker, and denied publication for an unshared asset. The authenticated private Photobook desktop/mobile scenario (which covers saved sticker replacement and color/pattern/image background rendering in editor/PDF) passed 4/4 on synthetic `ourspace_stage05_library6`. These results support AC1–3. Quality #713 is running on the exact source; AC4/task closure remain open until current exact-source CI and current-scope review are confirmed.



2026-12-18 final Quality evidence: GitHub Actions Quality #713 (run 50225250062) completed SUCCESS via workflow_dispatch on exact source/test SHA 36bcf1b4e65fc916534a52997d66f4160ccd8953; every verify-job step passed. The run verifies the pushed source tree containing this task, with the targeted synthetic DB case 1/1 and authenticated desktop/mobile background/sticker E2E 4/4 already recorded above. AC4 remains open because the task's current-scope independent review approval is not captured in the review dossier/task history yet. Do not treat the uncommitted later theme slice as part of this CI run.

Independent read-only review on exact source 7234373a accepted backgrounds and sticker replacement. Reviewed migrations 0270/0271 for current ACL-filtered draft, publication and history projections plus restore usage links; DB and authenticated editor/PDF cases pass; Quality #728 passed. Remaining AC satisfied.
<!-- SECTION:NOTES:END -->

