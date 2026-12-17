---
id: OS-AE2ZY7
title: Stage05.97 — expose saved Draft revision preview and restore
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:18.796Z'
updatedAt: '2026-12-17T09:12:19.844Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 PB-11
  - M01 §8.9
  - AC-63
---
# Stage05.97 — expose saved Draft revision preview and restore

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB11 §§8.9/12.4 requires useful revision history/recovery. Database writes before_restore/restore Draft revisions but current History lists publications only. Add authorized Draft revision list/read/preview/restore UI and commands preserving older evidence, stable identities and permission/media checks. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1) Trace the existing immutable Draft revision snapshots and publication History/Restore UI, including current authorization and media/Page projection rules. 2) Add owner/editor-authorized revision list and snapshot preview APIs that return no unauthorized or currently unreadable Page/media content. 3) Add an explicit confirmed restore command that restores a selected Draft snapshot through the existing versioned restore path, snapshots the pre-restore Draft, creates a new history revision, and fences concurrent edits without changing the historical snapshot. 4) Add API/PostgreSQL and authenticated desktop/mobile tests for read/deny/privacy, preview, restore/idempotency/conflicts, and retained history. 5) Run focused gates, independent exact-source review, and final-source CI before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation added in working tree: migration 0267 exposes owner-only Draft revision list/read and version-fenced restore while filtering Pages/media through current permissions; service and same-origin HTTP handlers expose list/preview/restore; History UI now lists, previews and confirms restore of saved Draft revisions with collaborator-unsaved guard. PostgreSQL regression covers owner/partner access, media revocation filtering, stable Page restoration, exact retry and immutable publication retention. Authenticated PB-11 E2E was extended for revision preview/restore/privacy on desktop and mobile. Local validation on this source: npm test 49 files/274 passed; npm run lint PASS; npm run typecheck PASS; npm run test:requirements 18/18 PASS; npm run build PASS (111 routes); Playwright discovery lists affected test in desktop and mobile. Local docker_engine is unavailable, so new DB-backed E2E/regression await CI. Exact-source independent review and final gates remain pending; do not mark done yet.

Independent read-only review completed against M01 source from 99224cd588afa5985f491ac6f929409de18624f4 through 074bce0b574bc85654b5fe751e2836f8c17865dd. Reviewer found no concrete defect in this task's reviewed implementation scope and judged local evidence aligned, but did not rerun tests. Exact-source GitHub CI and final acceptance remain pending; this review does not close other Stage 05 P0 gaps.



Quality #709 exact-source CI milestone: run `50014616358` on source/test SHA `4876238af38b405e30aaf2e05db69a3be8234859` passed lint, typecheck, unit, requirements, recovery artifact, audits, build, general E2E, DB setup/migration/seed, PostgreSQL integration (`npm run test:db`), and `db:runtime`. Storage startup is in progress. Task acceptance stays open pending its remaining focused evidence/review and final exact-source CI result.



Quality #709 update: Storage startup and failure-propagation probe passed on exact source/test SHA `4876238af38b405e30aaf2e05db69a3be8234859`; Photobook privacy/responsive E2E is now running. No task acceptance was closed at this interim gate.



Quality #709 final result (run `50014616358`, exact source/test `4876238af38b405e30aaf2e05db69a3be8234859`): setup through Storage/failure-propagation passed, including 49 unit files/275 tests and PostgreSQL integration. Photobook E2E failed 22 passed/2 failed/2 skipped: desktop Canvas DELETE expected 200 but received 409; mobile Publish remained disabled because disconnected presence session 2 reported unsaved changes while sessions 3 and 4 were last saved. Diary, recovery, sharing, later DB and auth gates were skipped. Local synthetic DB repeat passed 5/5. No AC was closed; synchronize/reproduce the E2E state before deciding whether product behavior needs change.
<!-- SECTION:NOTES:END -->

