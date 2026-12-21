---
id: OS-5W9T7Y
title: Stage05.90 — support Book cover theme and initial presentation choices
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:00.088Z'
updatedAt: '2026-12-21T01:23:43.877Z'
completedAt: '2026-12-21T01:23:43.877Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 PB-02
  - M01 PB-03
---
# Stage05.90 — support Book cover theme and initial presentation choices

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB-02/03 §§4.2,5.4–5.5 require cover/theme/initial-template choices, explicit sharing choice and Book overview metadata/activity. Current create accepts title/description/orientation only. Implement the approved choices with Private default and deliberate sharing; preserve permission boundaries and defaults. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Create flow offers a default cover or an explicitly selected, currently authorized M02 image; a private/revoked/deleted image is denied and never leaks in library or Overview.
- [x] #2 Create flow offers Portrait/Landscape, a supported M01 theme, and a canonical initial template or blank Page; the created Book and opening Page reflect those choices atomically and retries do not duplicate either.
- [x] #3 Create flow remains Private by default; when the owner explicitly shares, it grants only the active partner and selected supported role after server-side space/account authorization.
- [x] #4 Authorized Book Overview and library cards show current cover/theme, owner/collaborators, Draft/Published state, dates, authorized Page count, publication version, and recent activity without exposing Draft/private Page data to viewers.
- [x] #5 Synthetic PostgreSQL/API allow-deny/idempotency tests and authenticated desktop/mobile create/Overview E2E pass for defaults, selected cover, theme/template, explicit sharing, revoked media, and role/privacy projections; independent review and final-source CI pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Trace current Book create/list/detail models, migration invariants, template catalog, media picker authorization, and share grant commands; map PB-02/03 required fields to existing authoritative services before choosing schema changes.
2. Extend Book create as an idempotent private-by-default command for authorized cover media/default cover, theme, template/blank starting page, and explicit optional collaborator role; server rechecks owner, media use permission, and target account/space. Preserve current create form inputs across recoverable errors.
3. Render selected cover/theme/orientation, owner/collaborators, state, dates, page count, publication version, and permitted recent activity in overview/cards without revealing private Draft/Page metadata to Viewers.
4. Add synthetic PostgreSQL/API allow-deny and idempotency tests plus authenticated desktop/mobile create/overview E2E for defaults, valid choices, media revocation, explicit sharing, and role projections.
5. Run lint/typecheck/unit/requirements/PostgreSQL/migration/build and M01 desktop/mobile E2E; request independent review and exact-source CI before closing ACs.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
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



2026-12-18 theme slice: Added a supported Book theme choice (classic default, warm, minimal) to the create form and an additive migration that persists the selected value atomically with the private Book/opening Page and command receipt. TypeScript service tests passed 54/54; `npm run lint`, `npm run typecheck`, and `npm run build` (111 routes) passed. Synthetic PostgreSQL `test_m01_photobook_create_persists_supported_theme_idempotently` passed 1/1, including selected theme/orientation, private grant default, same-command replay, conflicting retry denial, and unsupported-theme denial. Authenticated create/private-visibility E2E passed desktop/mobile 2/2 on synthetic `ourspace_stage05_library6`, after rebuilding so the production E2E server included the current theme selector. This verifies only a theme slice: cover choice, initial template selection, explicit sharing and full Overview metadata/activity are still outstanding. No task AC is checked and the task remains in progress; this slice has no independent review or exact-source CI yet.



Source/test checkpoint: the verified theme slice and the first matching Docs/Knows evidence were committed together as `f35c1e61260ad3945a86ee37346850048d50b5af` (`feat(m01): persist photobook creation theme`). At note time, `origin/master` remains `ee98512567fba587d8e4d0e024662a9fc3cc29fd`; push and exact-source Quality CI are pending. Independent review is also pending, and the task remains in progress with all AC unchecked.



2026-12-18 initial-template slice (local synthetic evidence): Added orientation-compatible selection from the canonical M01 template catalog to Photobook creation. The service resolves template IDs server-side and passes only catalog elements; migration 0276 seeds stable, freshly identified opening-page elements atomically with Book/Page creation, theme and idempotency receipt. Unit service tests passed 54/54; lint and typecheck passed; focused synthetic PostgreSQL test `test_m01_photobook_create_persists_supported_theme_idempotently` passed 1/1, covering selected `minimal-magazine`, persisted IDs, same-command replay, conflicting retry, and invalid fields/template. Authenticated create + private visibility + Reader/PDF E2E passed desktop/mobile 2/2 on synthetic database `ourspace_stage05_library6`; it verified the saved template ID and 3 unique canonical elements before exercising the existing flow. Build passed with 111 routes. AC2 is now locally checked. Cover selection, explicit creation-time sharing, full Overview metadata/activity, independent review, and exact-source CI for this slice remain open; no task closure.

2026-12-18: PB-02 initial-template slice committed as bf803459be9fb4abc8debcd548f0674a02cedbc8 and fast-forward pushed; verified origin/master matches. Quality #714 succeeded on predecessor fb72b6c and does not cover this change. Quality #715 (run 50250566569, workflow_dispatch) is running on exact SHA bf803459be9fb4abc8debcd548f0674a02cedbc8. AC2 remains checked from local service, synthetic PostgreSQL, and fresh-DB authenticated create/Reader/PDF evidence; cover, sharing, Overview and review remain open.

Quality #715 progress: GitHub jobs API confirms exact source/test SHA bf803459be9fb4abc8debcd548f0674a02cedbc8. Lint, typecheck, unit, requirements, recovery artifact, audits, build, general E2E, DB startup/migration/seed, PostgreSQL integration, and db:runtime all passed. Local Storage startup is in progress; Photobook/Diary/recovery/sharing/auth gates remain pending. No further AC or finding status changed.

Quality #715 progress update: local Storage startup and Photobook E2E failure-propagation probe passed on exact source/test SHA bf803459be9fb4abc8debcd548f0674a02cedbc8. Photobook privacy/responsive E2E is now running; Diary, recovery, sharing, database/Auth gates remain pending. No acceptance criterion or finding status changed.

Quality #715 exact-source progress: Photobook privacy/responsive E2E and Diary privacy/conflict-safe responsive E2E both passed after the earlier lint/typecheck/unit/requirements/audit/build/general E2E/DB/storage gates. Isolated M01 database and asset recovery is in progress; sharing and final database/Auth gates remain pending. Task/finding status unchanged.

Quality #715 exact-source progress: isolated M01 database/asset recovery, Photobook sharing E2E, test:database, auth:start, and test:auth-env passed. test:auth is in progress; test:auth-http and final cleanup are pending. All listed code and M01-specific CI gates before auth passed; ACs/findings/status unchanged pending complete exact-source CI and review.

Quality #715 exact-source progress: test:auth passed after all prior M01, DB and setup gates. test:auth-http is in progress; service cleanup steps are pending. No task acceptance/finding status changed before complete run and independent review.

Quality #715 final exact-source result: run 50250566569, workflow_dispatch, head SHA bf803459be9fb4abc8debcd548f0674a02cedbc8, completed SUCCESS. GitHub jobs API confirms every gate and cleanup step succeeded, including PostgreSQL integration, Photobook/Diary privacy E2E, M01 recovery, sharing, test:database, auth and auth-http. This supports final-source CI for the template slice, but does not close AC1, AC3, AC4, AC5 or the task; cover, explicit initial sharing, full Overview and independent review remain open.

2026-12-18 explicit creation-time sharing slice (local, uncommitted): added migration 0277 and a `shareRole` create choice (private by default; viewer/commenter/editor). The DB routine includes the role in the idempotency fingerprint, derives the only recipient from the authenticated actor's active paired space, rechecks/locks that space and active partner, and inserts the grant in the same transaction as Book/Page creation. No target account/space is accepted from the client. Focused evidence on current worktree: `npx vitest run src/modules/photobooks/service.test.ts` 54/54; migration integration `MigrationIntegrationTests.test_m01_photobook_create_persists_supported_theme_idempotently` 1/1 including private default, active partner editor grant, idempotent retry, unpaired denial, and invalid-input denials; lint, typecheck and build (111 routes) pass; new authenticated create-sharing E2E 2/2 (desktop/mobile) on fresh synthetic `ourspace_stage05_create_share_20261218`, including partner denial for private and editor access after explicit sharing. Exact SHA, independent review and final-source CI are pending, so no AC/status changed. The older full private-book E2E on the same synthetic DB reached an existing intermittent desktop Publish gate with a disconnected session reporting unsaved changes (task `OS-0S5FV9`); do not treat that run as passing. The focused create-sharing E2E is green on both devices.

Push checkpoint: source/test commit `d94d45fc975d7a5a46b2b39cdce2e50d87f0933b` contains migration 0277, create-time sharing UI/service, synthetic PostgreSQL and desktop/mobile E2E plus the corresponding Known/Stage05 report checkpoint. `git push origin master` completed, and GitHub commit metadata confirms this exact SHA is present in MinhQuun/OurSpace. No push-triggered workflow exists for this SHA; exact-source Quality workflow_dispatch and independent review remain pending. AC1/3/4/5 remain unchecked; AC2 is the only checked criterion.

Exact-source Quality workflow dispatch: using the newly authorized ego-browser taskspace `Stage 05 quality CI d94d45f`, manually dispatched Quality #716 (run `50257655193`) through the GitHub workflow UI. GitHub API confirms `workflow_dispatch`, branch `master`, `head_sha=6c0ede903db592a52af69f7297338219f36155cc`, status `in_progress`. This is the latest docs-only checkpoint after source/test `d94d45fc`; application source/test tree is unchanged from that commit. No acceptance criteria/status changed; independent review and final successful CI remain pending.



Quality #716 progress update: GitHub jobs API confirms exact application/test tree (source commit d94d45fc; workflow head 6c0ede903db592a52af69f7297338219f36155cc) has passed lint, typecheck, unit, requirements, recovery artifact, repository/dependency audits, build, general E2E, DB start/migrate/seed, PostgreSQL integration (`npm run test:db`), and `db:runtime`. Local Storage startup is now in progress; Photobook and Diary E2E, recovery/sharing, database/auth and cleanup gates remain pending. No acceptance criteria, task status, or review finding changed.



Quality CI #716 failure diagnosis and local reproduction (2026-12-18): GitHub run 50257655193 failed in the broad Photobook privacy/responsive E2E. Root cause was test session state, not the sharing API: the test switched the shared Playwright context to the partner account and later assumed owner identity when creating a new explicitly shared book. Restored the owner cookie before creation, then explicitly restored the partner cookie before the final private-book visibility assertion. Added request payload assertion for shareRole=editor and verified the persisted grant is editor to partner by owner. Re-ran the exact focused spec on isolated synthetic DB ourspace_stage05_ci716_repro_20261218: desktop 1/1 and mobile 1/1 passed (51.7s). Other CI #716 steps were successful through cleanup; only Photobook privacy/responsive E2E failed, so downstream skipped gates remain unverified. Need dispatch exact-source Quality CI after committing the corrected E2E test and require terminal success; do not mark ACs complete based on local focused test.



Exact-source Quality follow-up: source/test fix `4c7d8ba47dde50e9aed76419575a945201289e9b` committed and fast-forward pushed to `origin/master`. Manually dispatched Quality #717 (`50263883098`) via the authorized ego-browser taskspace. GitHub run page confirms `workflow_dispatch`, branch `master`, exact full SHA `4c7d8ba47dde50e9aed76419575a945201289e9b`, status IN_PROGRESS. Focused local desktop/mobile E2E passed 2/2; full CI terminal outcome and independent review remain open.



Quality #717 final outcome (2026-12-18): terminal FAILURE at Photobook privacy/responsive E2E on the mobile variant, line 2250: canvas element DELETE returned HTTP 409 (stale Page version). Desktop passed; 27 tests passed, 2 skipped, 1 failed. All preceding gates through PostgreSQL integration, `db:runtime`, Storage startup and failure-propagation passed. Downstream Diary, M01 recovery, sharing, database/Auth and cleanup gates were skipped. The owner/partner cookie correction is working; the next remaining issue was test handling of the editor's supported 409 path (UI preserves the element and reloads the Page). Test now verifies the element remains, awaits refresh, then retries deletion once. Focused E2E on isolated synthetic DB passed desktop/mobile 2/2 (55.9s). Fix commit `49c74e89` was pushed; dispatch exact-source Quality again and keep task ACs and independent review open.



Exact-source Quality retry: after pushing test commit `49c74e89f82b09fe57e6247ea1ed3036cf873e03`, manually dispatched Quality #718 (`50267199371`) through the authorized ego-browser taskspace. GitHub API confirms `workflow_dispatch`, branch `master`, exact head SHA `49c74e89f82b09fe57e6247ea1ed3036cf873e03`, and status QUEUED. Earlier #717 is terminal FAILURE on `4c7d8ba`; the new commit includes its stale-version conflict recovery assertion. Local focused desktop/mobile E2E passed 2/2. Full CI and independent review remain open.



Quality #718 final result (run `50267199371`): GitHub confirms workflow_dispatch on exact source/test SHA `49c74e89f82b09fe57e6247ea1ed3036cf873e03`; run and verify job completed SUCCESS. All gates and cleanup passed: lint, typecheck, unit, requirements, recovery artifact, repository/dependency audits, npm audit, build, general E2E, DB start/migrate/seed, PostgreSQL integration, db:runtime, Storage startup, failure propagation, Photobook privacy/responsive E2E, Diary privacy/conflict-safe E2E, isolated M01 recovery, Photobook sharing, test:database, Auth startup/environment/unit/HTTP. No AC or review finding status changed; cover media, full Overview, independent review and other Stage05 P0 gaps remain open. Markdown index, Stage05 build report, review index/audit and dated history updated before docs checkpoint.

PB-02/03 on base 1d116c0b. Migration 0278 and the create form support an optional M02 image. The transaction checks the current audience, rejects a changed cover on replay and never grants media access. Library and Overview recheck image authorization, show theme, participants, dates, page count and publication version, and limit reader activity to publication. Local migration and focused PostgreSQL test passed 1/1 (denial, rollback, replay, viewer isolation, revocation and deletion). Authenticated Playwright against ourspace_stage05_cover_20261218_01 passed 4/4 across desktop and mobile including actual PNG delivery and post-revocation API checks. Unit 278/278, requirements 18/18, lint, typecheck and build (111 pages) passed. Full M01, independent review and exact-source Quality are pending. AC2 remains checked and task remains in progress.

2026-12-19 — On the uncommitted worktree based on `1d116c0b`, `npx playwright test --config playwright.media.config.ts e2e/photobooks --reporter=list` against fresh synthetic `ourspace_stage05_cover_20261219_final01` passed 38 tests (19 desktop and 19 mobile) in 4.7 minutes with zero failures. The two opt-in CI failure propagation probes were skipped. AC40 peer updates arrived within two seconds in 40/40 samples per project (local p95 218.06 ms desktop and 109.97 ms mobile). `npm run test:m01:recovery` recorded successful desktop and mobile reads after restore, 74 tables, 8 assets, 279 migrations and rejection of corrupted and replayed artifacts. Artifact SHA-256 `4714d30fcb098145c9a3d88b7e665a975431ec1b5e5503f802598f115d46ee70`. Full PostgreSQL regression, independent review and Quality on the new commit remain pending.

Verified local `master` and GitHub `origin/master` at `75ffddc2f27bab5c3e1a6714edbf0a437f537fe4` after a fast-forward push. The commit includes migration 0278, tests, all five milestone reports and the Knowns records. The 28 staged files passed whitespace and credential-pattern checks. [Quality #719](https://github.com/MinhQuun/OurSpace/actions/runs/50452757776) was dispatched manually via ego-browser on that exact SHA and is in progress. Full local PostgreSQL integration is still running. The independent review of this change remains pending. The PB-12 trial was confined to an isolated test database.

2026-12-19 — AC1 and AC3 verified on 75ffddc2. The authenticated creation test passed on both browsers. Default Private creates zero grants and the partner sees no Book. Selecting a real PNG without shared access returned 403 and preserved input. With image access, the active partner alone received the requested editor grant and the PNG loaded. After revoking image access both library and detail omitted its ID and the cover fell back to the default. Synthetic PostgreSQL also checks an unpaired account, viewer, rollback, deleted image and conflicting/exact retries. AC4 and AC5 remain open pending the full presentation matrix, independent review and exact Quality result.

2026-12-19 — Full local PostgreSQL `npm run test:db` on the cover worktree through 0278 passed 116/116 in 1219.778 s, including both WebSocket probes. Quality #719 on 75ffddc2 remains in progress. No change to the independent review status.

Quality [#719](https://github.com/MinhQuun/OurSpace/actions/runs/50452757776) failed on `75ffddc2` after PostgreSQL 116/116 and the expected failure-propagation probe. Photobook desktop Publish remained blocked after 15 s. The active session was saved but disconnected session 2 on Page 1 still reported pending changes. Photobook totals 27 passed, 1 failed, 2 probe skips. The crop-peer E2E checks only lowercase pending text while the connected state uses uppercase. The check after closing can also observe the previous live roster. Keep Publish fail-closed. [Quality #720](https://github.com/MinhQuun/OurSpace/actions/runs/50454162242) is running on `683c6dbc`.

OS-5W9T7Y AC4 local evidence over `a11ec892`. PB-01/03 now label the owner and expose creation and update dates as time elements. Authenticated role tests passed 6/6 (three desktop, three mobile). Different titles distinguish Draft from Published. Owner cards and Overview show all three authorized Draft pages, the collaborator, dates and current publication version. The editor sees the shared Draft, real cover and role. Viewer and commenter cards and Overview show only the published title, one authorized Page, publication dates and one publish event. Direct private Page links cannot select a hidden Draft Page. Draft requests return 404. A fixture initially tried to edit an immutable grant in place and was corrected to revoke and regrant. AC5 remains open for independent review and exact-source Quality.

Local PB-01/03 source and role tests over `a11ec892` passed the full M01 suite (19 desktop, 19 mobile, two dedicated CI probes skipped). AC-40 40/40 within two seconds each, p95 216.40 ms desktop and 221.96 ms mobile. The built Reader and presentation bundle predates the new appearance history work. Lint, typecheck, 280 unit tests, requirements 18/18 and build passed. The separate OS-ATPTAV appearance work subsequently passed four focused unit tests and a build. Its browser evidence is still pending.

Verified HEAD, origin/master and GitHub master at a66f6cc7fb7cab9bb213ccedecefa6e2804940c6. Checked the fix(m01) subject, Stage 05.90, Related mappings and all 17 committed paths including five reports. Role checks 6/6, authenticated M01 38 passed, two CI-only skips. Quality #724 dispatched manually for that SHA and queued. Quality #723 is running on a11ec892. Local npm run test:db completed on the DI-04 schema through 0280 with 116/116 in 1250.351 seconds and successful WebSocket checks. Independent review is pending. No finding or task closed.

Quality #723 passed on a11ec89271714f9fd5a7467a9e407e412d2dc881, including PostgreSQL, M01 authenticated browser checks and recovery. Quality #724 is running on a66f6cc7fb7cab9bb213ccedecefa6e2804940c6. Quality #725 dispatched on master via ego-browser, pending on ab48b051dc30cf5c13cc5853f3a3114689201fe0. Local 0281 is excluded from these runs. No finding or task closed.

Quality #724 passed on a66f6cc7fb7cab9bb213ccedecefa6e2804940c6 (run 50497342959), including the role regression. Independent review and final-source confirmation remain pending.

Independent read-only review on exact source 7234373a accepted this task. Reviewed private-by-default creation, selected partner grant, role-specific Overview, cover access and revocation fallback. Integration and authenticated desktop/mobile cases passed and Quality #728 passed on this SHA. Remaining AC satisfied.
<!-- SECTION:NOTES:END -->

