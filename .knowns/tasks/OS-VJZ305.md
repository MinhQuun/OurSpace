---
id: OS-VJZ305
title: Stage05.103 — show authorized Book permission change history
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:33.189Z'
updatedAt: '2026-12-21T01:24:36.048Z'
completedAt: '2026-12-21T01:24:36.048Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 PB-12
---
# Stage05.103 — show authorized Book permission change history

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB12 §5.14 requires permission-change history. Current shared PermissionPanel/SharingPanel shows current grants only. Reuse the platform-owned audit/authorization boundary to expose permitted grant/revoke/change history for M01 without widening unrelated access. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The Book owner can read a chronological history of Book grant/revoke, publish-permission and Page access-mode changes for that Book; non-owners and other modules cannot read it.
- [x] #2 History entries identify the changed permission type, affected Book/Page or grantee, and timestamp using current supported data, without exposing private Page content or unrelated audit events.
- [x] #3 Synthetic PostgreSQL/API tests cover Book owner allow, non-owner deny, supported permission event types, pagination/empty state, and isolation from unrelated resource/module events.
- [x] #4 Authenticated desktop/mobile UI presents the owner history and its empty/loading/error states; targeted lint/typecheck/build and independent final-source review/CI pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1) Trace the current M01 Book sharing, Page access and publish-permission commands into the platform audit boundary; define the exact history fields that an owning Book user may see. 2) Add an owner/session-checked database read that returns only M01 Photobook grant/revoke, publish-permission and Page-access events for the selected Book, with no unrelated module events or private content. 3) Expose the read through the existing Photobook service/API and show it in the owner permission panel with a clear empty/loading/error state. 4) Add synthetic PostgreSQL and authenticated desktop/mobile positive/negative coverage for all supported permission changes and non-owner denial. 5) Run focused checks, independent review and final-source CI before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented in 5da9bf631709738954c4ae89232e558706e37d97 and pushed to origin/master. PostgreSQL integration test MigrationIntegrationTests.test_m01_photobook_private_create_list_and_opening_page passed 1/1 on the migration, including owner allow/non-owner deny, Book grant/revoke, publish grant/revoke, Page access, empty/pagination and resource/module isolation. Authenticated book-sharing E2E passed desktop/mobile 2/2 on fresh synthetic DB ourspace_stage05_m01perm_20261215b4. Targeted service/HTTP tests 85/85, lint, typecheck and build (111 routes) passed. Independent reviewer approved source scope at exact SHA 5da9bf6. GitHub Actions returned no workflow runs for push; workflow_dispatch is the only configured trigger, so final-source CI is pending and AC 4 remains unchecked.

Independent read-only review completed against M01 source from 99224cd588afa5985f491ac6f929409de18624f4 through 074bce0b574bc85654b5fe751e2836f8c17865dd. Reviewer found no concrete defect in this task's reviewed implementation scope and judged local evidence aligned, but did not rerun tests. Exact-source GitHub CI and final acceptance remain pending; this review does not close other Stage 05 P0 gaps.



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

2026-12-19 — PB-12 regression after 0277. A fresh synthetic editor Book (legacy signature) and viewer Book (0278 cover signature) each had one active grant and zero owner history entries. The 0264 read requires an M10 permission event. Registration instead stores the Book ID in a photobook.register.presentation receipt. A disposable database trial joined the actual registration audit to the original grant, restricted to the owner and Book creation window. Each history then returned one entry. Partner denial, revoke, exact creation retry without resurrecting access, regrant as viewer, distinct event IDs and offset pagination passed. This experiment is outside the current source. AC1 reopened pending a tracked migration and regression coverage. AC4 and independent review remain pending.

PB-12 on `75ffddc2` — applied the candidate 0279 twice with the migration runner in isolated `ourspace_stage05_initialhistory_20261219_01`. It projects the registration event with the original grant timestamp and excludes separately audited grants. The Playwright creation and standard sharing cases passed 4/4 on desktop/mobile. The Book owner sees one editor grant in UI and API. The editor has no history panel and receives HTTP 403. Lint, typecheck, unit 278/278 and requirements 18/18 passed. The candidate remains outside the main migration directory until the earlier 0278 suite finishes. Fresh installation, updated PostgreSQL regression, independent review and new Quality are pending. #719 covers only `75ffddc2`.

PB-12 on base `75ffddc2` with candidate 0279 and the new history retry button. Fresh install and repeat of 280 SQL migrations via an isolated copy passed both test_m01_photobook_create_persists_supported_theme_idempotently and test_m01_photobook_private_create_list_and_opening_page (2/2). Revoke and regrant yield three unique ordered entries, with the original timestamp preserved across pagination and exact retry. Editor requests fail with 403. Build (111 routes), lint, typecheck, unit 278/278 and requirements 18/18 passed. Four focused desktop/mobile cases passed after adding a delayed 503 and successful in-place retry. The complete authenticated M01 Playwright suite on fresh `ourspace_stage05_pb12_20261219_full01` passed 38 (19 per project), zero failed, two opt-in failure probes skipped. AC40 40/40 under two seconds per project, p95 214.66 ms desktop and 215.28 ms mobile. Review and CI for PB-12 are pending. Quality #719 is for the preceding cover milestone only.

PB-12 implementation on base `75ffddc2`. Migration 0279 in `db/migrations` is byte-identical to the isolated installation (SHA-256 `b1bf4206c6ab9400e37f0e442d4bc2d732089f16a58999344d49afe781cbd1e5`). Direct tests of Book creation/history and concurrent repeatable migration passed 2/2. `npm run test:m01:recovery` passed 2/2 with 74 tables, 8 assets and 280 migrations. AC1 rechecked after verifying owner-only grant history through revoke and regrant. AC4 remains pending independent review and exact-source CI. No change to REV-0034/0035/0036.

PB-12 commit `683c6dbcaee4cf9a49e20dbf8523a361860316b5` pushed fast-forward and verified against GitHub `master`. All 17 staged files passed whitespace and credential-pattern checks. The commit includes the five Stage 05 reports. Dispatched [Quality #720](https://github.com/MinhQuun/OurSpace/actions/runs/50454162242) via ego-browser on that exact SHA. It is queued behind [#719](https://github.com/MinhQuun/OurSpace/actions/runs/50452757776) on `75ffddc2`, which is running the PostgreSQL suite. The workflow keeps the active run. No CI success or independent acceptance claimed.

On verified `683c6dbc`, [Quality #720](https://github.com/MinhQuun/OurSpace/actions/runs/50454162242) failed the mobile Photobook Publish gate. PostgreSQL 116/116 and the intentional CI failure probe succeeded. The main Photobook run reported 27 passed, one mobile failure and two opt-in probe skips. The owner was saved, but disconnected Page 1 session 2 was still pending after 15 s, as on desktop in #719. The Diary and later gates were skipped. [Quality #721](https://github.com/MinhQuun/OurSpace/actions/runs/50456515918) is now running on `7ebc8853` with the Undo and presence regression changes. Neither workflow contains DI-04.

Integrated Quality #721 on 7ebc8853 succeeded and includes PB-12 history from 683c6dbc. The failure of #720 was in mobile Publish. No independent sign-off for the creation-time grant fix yet.

Independent read-only review on exact source 7234373a accepted creation-time grant history. Reviewed migration 0279 owner-scoped history, authenticated create/share/revoke history, denial and pagination tests, and current-source Quality #728. Remaining AC satisfied.
<!-- SECTION:NOTES:END -->

