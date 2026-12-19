---
id: OS-H2WRJX
title: Stage05.99 — complete M01 asset picker album and multiple selection workflow
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:23.312Z'
updatedAt: '2026-12-19T05:56:48.562Z'
completedAt: '2026-12-19T05:56:48.562Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 PB-09
---
# Stage05.99 — complete M01 asset picker album and multiple selection workflow

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB09 §5.11 requires album browsing/filter and multi-item selection. Current M01 picker only searches and appends one image. Reuse existing M02 boundaries for authorized album/media discovery and confirmed batch placement; retain privacy choices, idempotency and failure/retry clarity. Existing M02 upload UI may remain delegated. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authorized album browsing, search and filters show only media the current account/session may read, including correct empty and unavailable states.
- [x] #2 Users can preview and select multiple media items and explicitly confirm adding the selected items to the current Page.
- [x] #3 When a selected private source is placed in a shared book, the existing scope warning and confirmation apply; each placement remains idempotent and a partial failure identifies successful/failed items and supports retry without duplicating successes.
- [x] #4 Desktop/mobile E2E and database/API evidence covers authorized albums, denied private media, multi-selection, confirmation, partial failure and retry; independent review and final-source gates pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1) Inspect M02 album/list and variant APIs plus the existing Photobook single-image picker/place flow; identify their ACL and idempotency contracts. 2) Extend the picker UI with album browsing/filtering, search, previews and multi-selection using only authorized M02 results. 3) Add a confirmed add-selected flow that reuses the existing per-item permission/share confirmation and idempotent placement contract, reports partial success and supports retry of only failed items. 4) Add focused unit/database/API and authenticated desktop/mobile E2E coverage for accessible/private media, albums, batch selection, partial failure and retry. 5) Run targeted lint/typecheck, relevant PostgreSQL integration, production build, E2E and independent review; record exact evidence before closing.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Started 2026-12-14 after Stage05.98 source-selection tests. PB-09 §5.11 specifies authorized album browse, search/filter, multi-select, preview, add-to-page and a clear scope warning when private assets enter a shared book.

Independent Stage05 review follow-up on 2026-12-14 approved AC1–3 over working tree based at 2da0653: picker controls and handlers prevent search/placement overlap; exact-command retry for ambiguous share failures remains; 0262 uses ACL-filtered functions and provisioner-aligned limits. Added delayed `/api/media/picker` regression; focused desktop+mobile E2E passed 2/2 (16.7s) against synthetic DB `ourspace_stage05_picker_20261214_2da0653`. AC4 local coverage/review are satisfied; final-source commit and CI remain pending.

Final local Photobook suite follow-up on the fresh synthetic DB `ourspace_stage05_final_20261214_a1` passed 24 tests with two intentional CI failure probes skipped (26 total) across desktop/mobile in 3.9m. This includes album/tag/search filtering, allowed and denied album/media access, multi-select, privacy choices, ordinary and shared-copy exact retries, the delayed-search interlock regression, image-style, copy, source selection, library/Reader/PDF and collaboration. The initial run against a previously reused DB exposed stale fixture/budget failures; the fresh DB rerun confirmed those archive/revocation/sync cases pass after the test fixes. Independent review approved AC1–3. AC4 remains open for committed-source CI.

2026-12-14 continuation verification: re-ran full `npm run test:db` on the current working tree; PostgreSQL/migration suite completed `Ran 111 tests ... OK` (27m21s), including M01 copy history, publication/PDF source, Diary privacy/snapshot, leases, image styling, >1,000-page reorder, and collaboration WebSocket durability/revocation. Authenticated Diary E2E on fresh synthetic `ourspace_stage05_final_20261214_a1` passed desktop+mobile 4/4 (private Event Date/conflict and private media-only publish). Independent review follow-up examined commits after 99224cd through 2da0653 plus the M01 working-tree delta and found no new blocker in the reviewed scopes. GitHub `master` was rechecked at 2da0653a3505cc0ae75d72dbab21330bb5f18027; push-event workflow runs for that SHA are empty. Source remains uncommitted, so keep final-source AC unchecked pending staged-scope commit/push and CI.

2026-12-14 final local verification on the current M01 working tree based on 2da0653, using fresh synthetic PostgreSQL `ourspace_stage05_m01qa_20261214_b3` (migrations 0260–0263) and private local Storage: full `npm run test:db` PASS 112/112 (1591.802s); Playwright CI Photobook group desktop/mobile PASS 24 with 2 intentional probes skipped (3.6m), Diary PASS 8/8 (23.9s), sharing PASS 2/2 (9.9s); isolated backup/recovery PASS 2/2 (7.8s), restoring 72 tables, 8 assets, 264 migrations. Full `npm run lint`, `npm run typecheck`, `npm test` (49 files / 268 tests), `npm run test:requirements` (18/18), and `npm run build` (111 routes) passed. An earlier combined suite had one desktop concurrency case timeout; that same case passed isolated (1/1) and in the CI-ordered full Photobook group (desktop/mobile). Independent review approved source ACs; keep final AC open until scoped-source commit/push and GitHub CI pass on the exact source SHA.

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

AC4 accepted for Page media selection. The December 14 AC1–3 approval and follow-up review through 074bce0b cover the picker in 8c9b7fc1. Page media controls are unchanged through 49c74e89. Checked the delayed search interlock, album/tag filtering and desktop/mobile batch case. A lost committed share and partial placement reuse the exact two original commands and yield one shared image, one copy and zero private originals. The peer receives 404 for the original and 200 for the authorized copy. PostgreSQL includes test_m01_private_page_media_requires_explicit_share_or_copy. Quality #718 (run 50267199371) passed on exact source/test 49c74e89f82b09fe57e6247ea1ed3036cf873e03. Acceptance covers this task only, with independent review scope as recorded above.
<!-- SECTION:NOTES:END -->

