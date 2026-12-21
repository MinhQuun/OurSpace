---
id: OS-W9V7EB
title: Stage05.91 — preview confirm and recover Book orientation changes
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:02.375Z'
updatedAt: '2026-12-19T05:56:18.128Z'
completedAt: '2026-12-19T05:56:18.128Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §6.2
  - M01 EX-25
---
# Stage05.91 — preview confirm and recover Book orientation changes

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §6.2 and EX-25 require later Portrait/Landscape changes with preview, confirmation and recoverable layout. Existing tests cover creation orientation only. Implement the actual change operation with conflict protection, Reader/PDF consistency and recovery. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The owner and authorized editors can preview the target Portrait or Landscape page shape before any mutation, with the number of affected pages and a warning that elements will not be automatically cropped or removed.
- [x] #2 Applying an orientation requires explicit confirmation and the current Book version; stale versions conflict, and all Page content, element geometry, media references, and immutable Published snapshots remain unchanged.
- [x] #3 The previous orientation can be restored through an authorized, idempotent recovery command; the new orientation is reflected consistently in the Book overview, Reader, and PDF output.
- [x] #4 Synthetic PostgreSQL/API tests and authenticated desktop/mobile E2E cover preview, allow/deny, confirm, stale-version conflict, restore, and Reader/PDF consistency; independent review and final-source CI pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect approved M01 §6.2/EX-25, the Photobook model, Reader/PDF sizing and existing versioned mutation/recovery patterns. 2. Design an owner-authorized, versioned orientation command that previews changes, requires explicit confirmation, preserves all Page element data without cropping, records a restorable prior state and rejects stale writes. 3. Add service/HTTP/database tests and a desktop/mobile authenticated flow covering preview, confirm, conflict, restore and Reader/PDF consistency. 4. Run focused gates on a fresh synthetic database, then commit/push only Stage 05 files and request independent review; exact-source CI is a separate required closure gate.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-15 implementation checkpoint: Added migration 0265 with version-fenced orientation mutation, current owner/editor authorization, idempotent receipts, and recovery records that any currently authorized Book owner/editor can restore; unauthorized accounts are denied. The Book Pages and immutable Published snapshot are untouched, and changing a Published Book moves the live Book to Draft while preserving its publication. Added authenticated editor preview/confirm/recovery UI and GET/PATCH/POST handlers. Focused synthetic PostgreSQL test passed 1/1, including editor change, owner restore, outsider denial, stale version, unconfirmed request, replay, and exact Page/publication preservation. Photobook service + HTTP tests passed 87/87; typecheck, targeted ESLint and production build (111 routes) passed. Authenticated source-selection E2E with orientation assertions passed desktop/mobile 2/2 on fresh synthetic `ourspace_stage05_orientation_20261215b`; it checks affected Page count and no-crop warning, Draft orientation in overview/PDF, immutable Published portrait Reader, landscape PDF MediaBox, restore and unchanged Page/snapshot rows. Exact-source commit review and CI remain open, so the task and ACs stay in-progress.

The 2026-12-15 focused evidence above now verifies AC1 through AC3. AC4 remains unchecked until independent review and exact-source CI are available.



2026-12-15 independent review rejected commit 433de6f: orientation change, restore, and recovery listing did not require the editor membership and Couple Space to remain active. Added corrective migration 0266_m01_orientation_active_space.sql, which adds both active-state predicates to all three functions while leaving the already-pushed 0265 migration unchanged. Expanded the synthetic PostgreSQL regression to change orientation as an editor, start Space disconnection, then prove a second change, recovery listing, and restore all fail without changing the Book or consuming the recovery. Focused regression passed 1/1 on the migrated disposable database. Independent follow-up review and exact-source CI are still required; AC4 stays open.



Independent follow-up reviewer approved exact commit e00d7d2. Reviewer confirmed the migration updates all three authorization guards and the regression sends valid change/list/restore requests after `disconnecting`, then verifies orientation, outstanding recovery, and successful receipt state are unchanged. Reviewer could not run Docker in their environment; our focused PostgreSQL regression passed 1/1. Quality gates run #697 is in progress on master; leave AC4 unchecked until the exact-source run completes successfully.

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

AC4 accepted for orientation. Independent correction review approved e00d7d2 and subsequent review through 074bce0b. No changes to orientation-specific files or the source-selection scenario through 49c74e89. Inspected the 0266 active membership/space checks and passing test_m01_photobook_orientation_change_is_versioned_recoverable_and_non_destructive. It verifies confirmation, exact replay, stale denial, owner restore, Page and publication equality, plus denial of all three editor operations on disconnect. The desktop/mobile source-selection scenario in the passing Photobook suite checks page count, no-crop warning, Published portrait, landscape PDF MediaBox and restore. Quality #718 (run 50267199371) passed on exact source/test 49c74e89f82b09fe57e6247ea1ed3036cf873e03. Acceptance covers this task only, with independent review scope as recorded above.
<!-- SECTION:NOTES:END -->

