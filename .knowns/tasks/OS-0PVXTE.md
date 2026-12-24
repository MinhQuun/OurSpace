---
id: OS-0PVXTE
title: Stage06.15 — M05 linked content and scheduled reveal privacy
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
createdAt: '2026-12-21T09:32:36.312Z'
updatedAt: '2026-12-24T07:05:03.609Z'
completedAt: '2026-12-24T07:05:03.609Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D20
  - AC-M05-60..63
  - M05 §23.1
---
# Stage06.15 — M05 linked content and scheduled reveal privacy

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete M05-side source contracts for linked Media, Diary, Special Moments and other approved integrations with per-source authorization. Protect linked metadata across calendar, notifications, search and export.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 M01/M02 references remain independent and unavailable links are hidden without deleting the Event or granting source access.
- [x] #2 M08 unrevealed content and time metadata remain protected even on shared anniversaries. Verify before and after reveal and after revoke.
- [x] #3 Audit M06/M09/M10 contracts and prove allow/deny paths in PostgreSQL and authenticated desktop/mobile tests.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Trace resource and reveal checks at source, mapping each approved contract to M05. Implement reference-only links and per-viewer projections. Exercise denial, revoke, deletion, reveal and replay on fresh PostgreSQL and both browser projects.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage 06.18 audit after M05 06.17 push `7d200f2c64524dda6ec49d9fc65053f88bb9930a`: approved AC-M05-60..63 are at master spec lines 7359-7362. M05 migration 0301 and its current source API support only M03/M04 resource links; M01 Diary and M02 Media are not connected to M05 UI/API. M02 already has the M05 `event` usage contract in migration 0194 and `MediaService.linkUsage`; each media read can recheck the live source ACL. M08 BRD requires existence, metadata, content and attachment permissions to stay separate and says Secret scheduled content must not appear in Calendar before reveal. This checkout has no M08 app module or M08 domain migrations; only the schema rename/registry exists. M05 cannot verify an actual pre-reveal/post-reveal/revoke transition against an M08 source that is absent. ACs remain unchecked; do not fake the reveal state or import M08 into Stage 06. Next implementation/review should add only M05-side reference projections backed by live source authorization and record M08 integration as a precise dependency until a real M08 contract exists.



M05 06.18 local implementation on top of pushed `7d200f2c64524dda6ec49d9fc65053f88bb9930a`: migration 0305 adds a no-store M05 projection over M02's existing `event` media-usage links. It returns only live media whose Event and media ACL both allow the current actor and whose source is not deleted; it never copies the asset. Event Detail now supports M02 picker references and safe unlink under the M02 owner/usage-creator rule. Fresh synthetic PostgreSQL test `test_m05_event_media_reference_rechecks_media_acl_and_never_copies_source` passed 1/1; authenticated desktop and Pixel 7 source-links E2E passed 4/4, including link, partner deny, media grant allow, revoke hide and unlink without deleting Event or Media. Fresh runtime provisioning now explicitly grants the existing M02 usage functions and the new M05 projection. This only covers the M02 Media part: M01 Diary references remain absent, and the checkout still has no M08 app/schema/reveal transition. All three task ACs remain open pending those contracts, full search/reminder/export projection coverage and independent review.



06.18 checkpoint pushed as `cb75e318d239c7a144f80496d3f797006f73d9bc` on origin/master after all local M05 gates passed. Manual exact-source Quality #752 is running: https://github.com/MinhQuun/OurSpace/actions/runs/51228878720. Quality #751 passed on prior 06.17 SHA `7d200f2c64524dda6ec49d9fc65053f88bb9930a`. ACs remain unchecked: M01 Diary and M08 reveal remain unimplemented/unverified; no independent review claim.



06.19 M01 Diary implementation evidence on local WIP based on pushed `cb75e318d239c7a144f80496d3f797006f73d9bc`: migration 0306 extends M05 references to M01 and delegates availability/title/date to `app_internal.browse_diary`, so draft/published/share/Trash/current ACL rules remain M01-owned. Event Detail links only entries the actor can manage, shows no body/content, rechecks source permission per read, and unlinks without deleting the Event or Diary. PostgreSQL `test_m05_diary_reference_rechecks_m01_projection_and_never_copies_source` passed 1/1; authenticated source-links E2E passed 6/6 across desktop and Pixel 7 with M03/M04, M02 and M01 references. A discovered DATE-to-JavaScript timezone serialization error was fixed by selecting date fields as text and the 6/6 E2E rerun passed. AC1 is checked on this local evidence. AC2 remains open because this checkout lacks M08 reveal API/schema; AC3 remains open for M06/M09/M10 integration audit and role coverage. No finding/review closure claimed; exact-source Quality is pending the next commit.



06.19 checkpoint commit `66eab9a292168112101c0764435a80e5a41292f9` is fast-forward pushed and confirmed by GitHub commit fetch. Manual exact-source Quality #753 is pending: https://github.com/MinhQuun/OurSpace/actions/runs/51231611198. Local complete M05 PostgreSQL passed 11/11 and authenticated source-links desktop/mobile passed 6/6; AC1 remains checked. AC2 (real M08 reveal) and AC3 (M06/M09/M10 contract audit) remain open.





06.20 outbox/source-link regression on the 06.19 base: authenticated E2E search/export created M04 and M01 links for one Event and exposed a uniqueness collision because link outbox identity used the Event ID and version. Added migration 0307 to key linked/unlinked outbox events by link ID, preserving Event IDs in audit records. Expanded `search.spec.ts` asserts two independent linked outbox events and two independent unlink events for the same Event, while M01 revoke/search/export redaction still hold. Full M05 PostgreSQL passed 11/11; authenticated search plus source-links E2E passed 8/8 (desktop/mobile); all unit 336, requirements 18, lint, typecheck, and 122-route build passed. This strengthens AC1 and search/export evidence, but AC2 remains open without the actual M08 reveal API/schema and AC3 remains open without M06/M09 contracts and broader cross-module tests. Stage 06 remains in progress.





Push/Quality evidence: commit `9892f18992755879b4ebb63e76e4f2a0500e3034` was fast-forward pushed to origin/master and fetched from GitHub. Manual exact-source Quality #754 is queued on that exact SHA behind in-progress #753: https://github.com/MinhQuun/OurSpace/actions/runs/51234001376. Local AC1/search-export source projection tests still pass; AC2/AC3 stay open.





Full M05 verification after the 06.20 outbox fix: authenticated Calendar suite passed 18/18 across desktop and Pixel 7, including lifecycle, attendance, recurrence, reminders, conflicts, search/export, and M01/M02/M03/M04 references. The existing `calendar_event_read=120/60s` policy was kept. The long combined lifecycle E2E now distributes independent actions across its two authenticated test accounts, avoiding the test exhausting one actor's budget. No production rate-limit change was made. AC2/AC3 remain open.



06.20 exact-source follow-up: commit 8de44b2ab2a8b988f9ab1f1fbdc0cd89c59f16cb is pushed and verified on GitHub master. Manual Quality #755 (run 51236882065) is pending on this exact SHA; GitHub reports no jobs started yet. Quality #753 is still in progress on older 66eab9a… and #754 is queued on 9892f189…. Local authenticated full Calendar E2E passed 18/18 desktop/mobile with the existing 120-read/minute policy unchanged. AC1 remains checked; AC2 still lacks the M08 reveal source API/schema and AC3 still needs M06/M09/M10 contract proof. No review/finding closure or Stage 06 completion is claimed.



2026-12-24 local final-source verification on base `794bae493c274a8533254ebea89e62309a49d192`: lint, typecheck, Vitest 354/354, requirements 18/18, targeted PostgreSQL M05 18/18 and production build 122 routes passed. Fresh synthetic `ourspace_m05_stage6_final` ran authenticated Calendar desktop/Pixel 7 E2E 38/38. Full repository `test:db` was stopped by user request due runtime and is not claimed. `test_m05_cross_module_contracts_ownership_roles_and_disconnect` audited M06/M08/M09/M10 contracts: resource registry has zero M06/M08/M09 tables/functions, M10 resource insert is rejected by check, M05 role policies expose only viewer/editor, commenter grant denied, cross-module source links denied 42501 with no links/grants/receipts/audit/outbox, viewer grant/revoke/replay and stale version handled, frozen grant/shared write denied while owner revocation remains available, active-space read grace allowed and expired grace denied, runtime role has no direct writes. Authenticated `contracts.spec.ts` proves those allow/deny paths and absence of synthetic module/source markers in API/UI on desktop and Pixel 7. AC3 checked. AC2 remains OPEN: this checkout has no M08 app module, reveal schema/API or testable Special Moment data, so before/after reveal and post-revoke privacy cannot be exercised; no waiver recorded.



2026-12-24 Stage 06 re-entry at source HEAD e599bf5f631cee0e795474f3e354458a594e06fb (local branch master and local origin/master both point here): AC1 and AC3 remain checked; AC2 remains open and is now BLOCKED. Re-verified the checkout has no M08 domain module, domain migration, reveal API, or synthetic Special Moment lifecycle to exercise; M05 only has generic ownership/registry and negative contract assertions. Approved AC-M05-60 requires privacy validation before reveal, after reveal, and after revoke; a synthetic M05 marker cannot prove those M08-owned transitions. No waiver exists. M05 local evidence from the current Stage 06.32 report: lint, typecheck, Vitest 354/354, requirements 18/18, targeted PostgreSQL M05 18/18 (227.8 sec), build 122 routes, authenticated Calendar E2E 38/38 (19 desktop, 19 Pixel 7) on a fresh synthetic database. Full npm run test:db was stopped and is not a pass. Workflow quality.yml is workflow_dispatch-only; GitHub reports no workflow_dispatch run for e599bf5f631cee0e795474f3e354458a594e06fb. The connected GitHub tool exposes no workflow dispatch action, gh CLI is unavailable, and live git ls-remote failed because github.com could not resolve in this environment. Resume after a real M08 reveal contract/schema/API and Special Moment test fixture exist, then test pre-reveal/post-reveal/post-revoke without expanding this M05 stage into M08 implementation.



06.35 exact-source gate recheck (2026-12-24): Quality #772 passed on `d1523916688c37936c5e049d66451522826db2ff` after retry of a failed Photobook E2E job; successful attempt passed all 40 verify steps, full `npm run test:db`, and authenticated Calendar desktop/mobile E2E 38/38. Quality #771 passed on the prior report SHA `8dd7fb229588a6060a7aed7a36161e435d7e5240`. Task remains BLOCKED and AC2 unchecked: M08 reveal source module/schema/API and synthetic Special Moment fixture are absent, so pre-reveal/post-reveal/post-revoke checks cannot be executed. No task closure or finding status change is claimed. Stage 06 remains IN_PROGRESS.

2026-12-24 re-entry: a limited real M08 Secret Surprise backend/API/detail projection is now implemented in OS-9FD6BT. Fresh PostgreSQL tests and authenticated desktop/mobile E2E verify Secret pre-reveal deny, private M05 Anniversary link with no source grant change, authorized post-reveal date/content, `opened=false`, source-Anniversary revoke hiding its date, and M08 grant revoke denying content. M05 Month/Week/Day/Agenda/Upcoming and search show no Surprise title/body/reveal year; M08 does not auto-create a shared Event or Calendar reminder (approved EX-M08-20). AC2 remains OPEN because approved AC-M05-61 specifically names a pre-reveal M08 Time Capsule, and no Capsule entity/scheduler/link fixture exists in this bounded Secret Surprise prerequisite. Do not claim Capsule AC61 or Stage 06 DONE until its real lifecycle can be exercised.

\n\n2026-12-24 Stage 06.37 integration checkpoint on working tree based on pushed `5381cf319f46b2a4012908f490b2070d24f7b650`: `npm test` passed 354/354; `npm run test:requirements` passed 18/18; `python scripts/integration_db.py -k test_m05` passed 18/18 (274.4s) after updating two stale assertions that had expected the `special_moments` schema to be absent. The assertions now require the real `secret_surprises` table, deny unrelated special-moments/cross-module tables, and still verify M05 does not emit M08/reveal/capsule reminders. Authenticated Calendar E2E passed 38/38 (19 desktop, 19 mobile) on a fresh synthetic database after migration, seed and least-privilege runtime provisioning. Targeted ESLint passed for `e2e/couple-calendar/contracts.spec.ts`; `python -m py_compile scripts/integration_db.py` and `git diff --check` passed. Quality is workflow_dispatch-only and was not dispatched at this integration checkpoint because AC-M05-61 remains blocked; Quality #772 is prior-source evidence. AC2 remains unchecked: no real M08 Time Capsule lifecycle exists in this checkout, so the approved pre-Scheduled-Reveal Capsule case cannot be truthfully tested. Do not mark this task DONE.

\n\nStage 06.37 source/test checkpoint commit `a37ad25ad3c8290eb25cb71d5e6be6dad564c236` was fast-forward pushed to origin/master; local HEAD and `git ls-remote` both verify that SHA. The 354 unit, 18 requirements, 18 selected PostgreSQL M05, and 38 authenticated Calendar E2E passes were run against the same file contents before commit. AC2 remains unchecked and task BLOCKED because M05 AC-M05-61 still requires testing a real M08 Time Capsule pre-Scheduled-Reveal lifecycle; this checkout has no such lifecycle. No exact-SHA Quality run is recorded.



2026-12-24 Stage 06.37 integration Quality checkpoint: manual Quality run #773 was dispatched from master and GitHub API confirms status=in_progress for exact tested/pushed SHA `a37ad25ad3c8290eb25cb71d5e6be6dad564c236` (https://github.com/MinhQuun/OurSpace/actions/runs/51520241375). This is an integration checkpoint, not the final Stage 06 gate. Do not claim Quality PASS until it concludes. AC2 remains unchecked/BLOCKED because AC-M05-61 requires an actual M08 Time Capsule pre-Scheduled-Reveal lifecycle; no such lifecycle exists in this checkout.



2026-12-24 Quality integration checkpoint completed: Quality #773 succeeded on exact source/test SHA `a37ad25ad3c8290eb25cb71d5e6be6dad564c236` (https://github.com/MinhQuun/OurSpace/actions/runs/51520241375). All workflow jobs passed, including lint, typecheck, unit, requirements, build, full npm run test:e2e, full npm run test:db, authenticated Couple Calendar desktop/mobile E2E, and database/auth/recovery checks. This satisfies the integration checkpoint only; final Stage 06 gate still requires evidence for the real M08 Time Capsule pre-Scheduled-Reveal AC-M05-61 behavior. AC2 remains unchecked and this task remains BLOCKED; no waiver or finding closure is claimed.

06.39 on master base 1848d9f93bcc563467ba06135a3cb2c2ccc6fefd. Independent reviewer capsule_review accepted corrections. Local unit 354/354, requirements 18/18, lint, typecheck, build passed. Selected PostgreSQL M05 20/20 (313.654s), with final post-lock concurrent reminder test rerun 1/1. Fresh ourspace_m05_final_0639_03 authenticated Playwright 42/42 (Calendar 20 per project, Secret Surprise 1 per project). Full test:db and final Quality pending. AC2 now verified against the real linked sealed Capsule in OS-BM1H60 and the personal Anniversary reminder in OS-2SETZ2. Secret Surprise and Capsule tests cover pre-reveal, independent source ACL, explicit open and revoke. Earlier AC1 and AC3 coverage reran in Calendar contracts, search and source-links.
<!-- SECTION:NOTES:END -->

