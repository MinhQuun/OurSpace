---
id: OS-1KPFX2
title: Stage05.98 — choose authorized Draft or Published read and PDF sources
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:21.193Z'
updatedAt: '2026-12-21T01:23:37.702Z'
completedAt: '2026-12-21T01:23:37.702Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 PB-04
  - M01 PB-13
  - M01 UC-13
---
# Stage05.98 — choose authorized Draft or Published read and PDF sources

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB03/04/13 UC13 describes deliberate current Draft/Published reading and export choice. Current projection is role-selected and PDF gets current book; publication preview cannot export. Add explicit authorized source selection without mutating or restoring content; recheck Page/media permissions and preserve immutable publication semantics. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authorized users can deliberately open either an immutable Published snapshot or an eligible Draft revision; unauthorized roles cannot select or read Draft content.
- [x] #2 Reader and PDF export use the explicitly selected source identity and preserve its Page order/content without restoring or mutating current Book state; Published content remains immutable.
- [x] #3 Every selected Page and linked media asset is checked against current access. Private Pages are consistently excluded from the export with a clear user-facing notice, and revoked/private content is not leaked in Reader, thumbnails, or PDF.
- [x] #4 Desktop and mobile provide clear source labeling and authorized source switching; PDF reports preparing/processing/completed/failed, supports safe retry/download, surfaces quality warnings, and warns that exported copies cannot be revoked.
- [x] #5 Database/API and desktop/mobile E2E evidence covers allowed Published and Draft source selection, denied Draft access, private Page omission, revoked media, stable export output, and no mutation of live state. Independent review and final-source CI pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1) Inspect current Reader and PDF source projection/authorization plus export state and the PB-04/PB-13/UC-M01-13 contracts. 2) Define a stable explicit source descriptor for Published snapshot or authorized Draft revision without mutating/restoring Book state. 3) Enforce authorization on every source, Page, and linked-media read/export; make the private-Page export policy explicit. 4) Add desktop/mobile source selection, clear PDF copy warning/status, and focused positive/negative persistence and E2E coverage. 5) Run focused and full relevant gates, document exact evidence, obtain independent review, and close only against final-source CI.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage05 work continues on the uncommitted source-selection slice. Verified AC1-3 against migration 0260 on a freshly created synthetic PostgreSQL database: owner selects Draft and immutable Published; viewer cannot read Draft; private Page is omitted; current media grant exposes the linked image and revocation removes it from Published output. The authenticated source-selection E2E passed desktop/mobile (2/2) on fresh synthetic `ourspace_stage05_source_20261214_bf9ad0a4`, including Reader/PDF source selection and unchanged publication/current Book state. Focused service/HTTP unit tests passed 83/83; typecheck, targeted ESLint and production build (111 routes) passed. AC4's PDF lifecycle/retry evidence and AC5 independent review/final-source CI remain open; task stays in-progress.



2026-12-14: Fresh synthetic DB `ourspace_stage05_source_20261214_bf9ad0a6` was created and migrated from the current repository migration files (0260/0261); older a4/a5 DBs retained an earlier 0260 body that filtered hidden Draft layers, so they were not used for final-source E2E. Added a deterministic print-frame race: hold the post-final-GET requestAnimationFrame callback, change the parent Reader source to force a keyed remount, then release it and verify window.print is never called. E2E now inspects the Draft source API payload for the hidden layer, changes it visible, snapshots every current Page row plus Book and immutable publication after that intentional edit, and proves the snapshots remain byte-for-byte unchanged after export and media revocation. It generates actual Chromium PDF bytes from the active print layout and checks Draft=3 pages / owner Published=2 pages, verifies selected-source print invocation, Published Reader private-page omission and media revocation, and exercises preparing/ready/processing/completed/failed status, a simulated 429, and a successful retry. It asserts low-resolution and external-copy-nonrevocation warnings. `npx playwright test --config playwright.media.config.ts e2e/photobooks/books/source-selection.spec.ts` passed desktop+mobile 2/2 on the current build; typecheck, targeted ESLint, build (111 routes), and `git diff --check` passed. Independent source review and final-source CI still pending; AC5 remains open.



2026-12-14: On fresh synthetic `ourspace_stage05_picker_20261214_a8`, added only runtime EXECUTE on `search_media_timeline_page` and `list_media_picker_variants` in migration 0261 (both already present in runtime provisioning), fixing the picker endpoint's denied response. The full Photobook library privacy/Canvas/PDF E2E passed desktop and mobile (1/1 each). Stabilized Book detail response waits to match URL pathname despite `?source=draft`, waited for the post-create refresh, and updated the editor permission-filtering assertion to expect a ready PDF containing only currently readable content. Targeted source-selection E2E and final-source CI/review remain pending.



2026-12-14 follow-up: On `ourspace_stage05_picker_20261214_a8`, `source-selection.spec.ts` passed desktop/mobile (2/2), and the full Photobook library E2E passed desktop/mobile (1/1 each). The library E2E covers real PDF failure/retry, privacy projection, Crop retry and undo, remote Canvas changes, and revoked reader export. Typecheck, targeted ESLint, and `git diff --check` passed. Independent review and final-source CI remain outstanding; AC5 stays unchecked.



2026-12-14 reviewer finding: exact `omitted_private_page_count` was exposed to readers and printed in Reader/PDF, revealing private Page counts. Removed the count column from `read_photobook_source`, service types, and UI; replaced count text with generic permission-filter notices and added API assertions that projections omit the count. AC3 is reopened until fresh DB E2E verifies the new projection and notices.



2026-12-14 privacy remediation verified: `read_photobook_source` no longer returns `omitted_private_page_count`; the service types/API omit that property. Reader and PDF always display generic access-filter notices. The source-selection E2E asserts both notices and asserts Draft/Published projections have no `omittedPrivatePageCount`; it passed desktop/mobile 2/2 on fresh synthetic `ourspace_stage05_privacy_20261214_a9`. Full Photobook library E2E passed on the same DB desktop/mobile 1/1 each. The mobile scenario initially hit the intentional photobook_read request budget after earlier subflows; its fixture now expires both photobook_edit and photobook_read windows at existing subflow boundaries, after which mobile and desktop passed. Production build succeeded (111 routes); AC3 is checked again. Independent follow-up and final-source CI remain pending; AC5 remains open.



2026-12-14 integration correction: Updated `scripts/integration_db.py::test_m01_explicit_photobook_source_selection` to assert the removed count field is absent for Draft, Published, current-reader and owner projections. The fresh disposable PostgreSQL regression passed (`Ran 1 test ... OK`) with the current migration set.

Independent Stage05 review follow-up on 2026-12-14 reviewed the working tree over 2da0653 and approved AC1–4: server-authorized source switching, stable source/Page identity and ordering with no export mutation, current Page/media ACL and revocation filtering without private counts, and export state/retry/warnings/actual PDF evidence. Reviewer says focused DB/API/E2E evidence is sufficient; AC5 remains open only for final-source CI and committed SHA. Re-ran `e2e/photobooks/books/source-selection.spec.ts` on synthetic `ourspace_stage05_picker_20261214_2da0653`: desktop+mobile PASS 2/2 (12.1s). Re-ran Photobook service/HTTP Vitest: 83/83 PASS; production build passed on current source.

Final local Photobook suite follow-up on fresh synthetic `ourspace_stage05_final_20261214_a1`: 24 passed, two intentional failure probes skipped (26 total) desktop/mobile in 3.9m, including source selection, privacy/revocation, actual PDF and export retry. Independent review approved AC1–4. AC5 remains open until final-source commit/CI.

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

Independent read-only review on exact source 7234373a accepted this task. Reviewed migration 0260 source authorization, immutable Published snapshot projection, Draft role restrictions, Page/media filtering and source-selection.spec.ts for access, UI switching, output and non-mutation. Later 0270/0283 projection changes are covered by the 0286 PostgreSQL suite and Quality #728. Final AC satisfied.
<!-- SECTION:NOTES:END -->

