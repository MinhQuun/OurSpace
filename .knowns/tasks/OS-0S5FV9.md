---
id: OS-0S5FV9
title: Stage05.96 — coordinate Publish with other editors pending changes
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:14.737Z'
updatedAt: '2026-12-17T09:55:09.798Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 UC-10
  - M01 EX-13
  - AC-61
---
# Stage05.96 — coordinate Publish with other editors pending changes

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §8.10 UC10 EX13 explicitly covers A publishing while B edits. Current publish gates only local active-page pending state. Implement authorized remote pending-state coordination and truthful publish feedback/confirmation without declaring another editor's unsaved work committed. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Presence reports each authorized editor session's pending-save state only for the Page the viewer can read; disconnect and access revocation clear or invalidate that state without exposing private Page metadata.
- [x] #2 Remote Simple text edits and Advanced Canvas drafts that are not yet acknowledged as saved block Publish with a clear explanation; no remote edits are represented as committed by the publish confirmation.
- [x] #3 Once all active authorized sessions report saved, Publish becomes available again; an unavailable or reconnecting presence channel fails closed until state can be verified.
- [ ] #4 WebSocket/database and authenticated desktop/mobile tests prove authorized pending-state visibility, private Page isolation, Publish block and recovery after durable acknowledgement, and disconnect/revoke handling; independent review and final-source CI pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1) Trace the authenticated Book presence room, current-page intent validation, permission-filtered roster projection, and server Publish/version-fence path. 2) Extend the transient presence protocol to report the active editor’s save state for the currently authorized Page; reject malformed/stale states and clear state on disconnect/revoke. 3) Surface remote pending-save status in the Book editor and disable/request confirmation for Publish until all active authorized editors on the relevant Page report saved; never claim their work was included before it is durable. 4) Add deterministic WebSocket/API and desktop/mobile E2E allow/deny, pending, ack, timeout/disconnect, and revoke coverage. 5) Run focused gates, obtain independent review, and close only on final-source CI.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-16 source inspection: detail.tsx currently requires a same-Page remote presence result (remotePendingForCurrentPage === false) before enabling Publish, renders pending/unverified explanations, and collaboration-editor clears remote state on disconnect/auth failure. All four ACs remain unverified; required DB/WebSocket and authenticated desktop/mobile allow/deny, acknowledgement, disconnect/revoke, independent review and exact-source CI evidence is missing. Do not close.


2026-12-16 verification (local working tree based on 51fd1f7e): the authenticated two-session E2E passed on desktop and mobile against synthetic PostgreSQL `ourspace_stage05_presence_20261216`. It exercises authorized same-Page pending state, Publish disabled while remote Simple text/Canvas edits are unacknowledged, Publish enabled after durable acknowledgment, and fail-closed/offline behavior. The PostgreSQL/WebSocket presence integration passed 1/1, including read-only non-blocking behavior, disconnect pending-state handling, revocation, and sibling tab isolation. Lint, typecheck, unit 274/274, requirements 18/18, and build 111/111 passed. ACs 1–3 verified locally; AC 4 remains open for independent review and exact-source CI.


Independent read-only review of commit 074bce0b574bc85654b5fe751e2836f8c17865dd found no concrete defect in the presence/pending-Publish scope and agreed the recorded local evidence supports the desktop/mobile and PostgreSQL claims. Reviewer did not rerun tests. GitHub has no workflow run/status for 074bce0; final-source CI remains required, so AC 4 stays open.

Independent read-only review completed against M01 source from 99224cd588afa5985f491ac6f929409de18624f4 through 074bce0b574bc85654b5fe751e2836f8c17865dd. Reviewer found no concrete defect in this task's reviewed implementation scope and judged local evidence aligned, but did not rerun tests. Exact-source GitHub CI and final acceptance remain pending; this review does not close other Stage 05 P0 gaps.



Quality #709 exact-source CI milestone: run `50014616358` on source/test SHA `4876238af38b405e30aaf2e05db69a3be8234859` passed lint, typecheck, unit, requirements, recovery artifact, audits, build, general E2E, DB setup/migration/seed, PostgreSQL integration (`npm run test:db`), and `db:runtime`. Storage startup is in progress. Task acceptance stays open pending its remaining focused evidence/review and final exact-source CI result.



Quality #709 update: Storage startup and failure-propagation probe passed on exact source/test SHA `4876238af38b405e30aaf2e05db69a3be8234859`; Photobook privacy/responsive E2E is now running. No task acceptance was closed at this interim gate.



Quality #709 final result (run `50014616358`, exact source/test `4876238af38b405e30aaf2e05db69a3be8234859`): setup through Storage/failure-propagation passed, including 49 unit files/275 tests and PostgreSQL integration. Photobook E2E failed 22 passed/2 failed/2 skipped: desktop Canvas DELETE expected 200 but received 409; mobile Publish remained disabled because disconnected presence session 2 reported unsaved changes while sessions 3 and 4 were last saved. Diary, recovery, sharing, later DB and auth gates were skipped. Local synthetic DB repeat passed 5/5. No AC was closed; synchronize/reproduce the E2E state before deciding whether product behavior needs change.

Local E2E checkpoint 2026-12-17: the authenticated private-Book desktop/mobile scenario now waits until the crop collaborator reports `saved` and the owner's participant list has no pending editor before closing that tab, then confirms no stale pending presence remains. On isolated synthetic DB `ourspace_stage05_pubdiag_20261217`, the affected flow passed 4/4 repeats (desktop 2/2, mobile 2/2), including Publish/PDF; lint, typecheck, and diff-check passed. Quality #709 on predecessor `4876238` remains failed (22 pass/2 fail/2 skip); exact-source CI and independent review for this change are pending, so no AC is closed.

Exact-source checkpoint 2026-12-17: source/test commit `8d6bb3984927303d20e8f9c5aff238dc7f92c23b` is pushed and remote verified. Quality #710 (`50020422345`) was manually dispatched from the authorized Stage 05 taskspace; GitHub API confirms workflow_dispatch, branch master, and exact head_sha. At note update, setup/checkout/toolchain/install passed and lint was running. No AC closed; CI and independent review remain pending.

Quality #710 progress update: exact source remains `8d6bb3984927303d20e8f9c5aff238dc7f92c23b`. GitHub jobs API now shows setup, checkout, toolchain/install, lint, typecheck, unit, requirements, recovery artifact, repository/dependency audit, and npm audit passed; production build is in progress. No AC closed; exact-source downstream gates and independent review remain pending.

Quality #710 progress update: exact source `8d6bb3984927303d20e8f9c5aff238dc7f92c23b`. GitHub jobs API confirms lint, typecheck, unit, requirements, recovery artifact, repository/dependency audit, npm audit, build, Playwright install, general E2E, DB start/migrate/seed passed. PostgreSQL integration (`npm run test:db`) is running; later M01-specific gates are pending. No AC closed.

Quality #710 progress update: exact source `8d6bb3984927303d20e8f9c5aff238dc7f92c23b`. PostgreSQL integration (`npm run test:db`) has now passed after all previous setup, lint, typecheck, unit, requirements, audit, build, general E2E and migration/seed gates passed. `db:runtime` is in progress; Storage, failure-propagation, Photobook/Diary, recovery, sharing and auth gates remain pending. No AC closed.

Quality #710 progress update: exact source `8d6bb3984927303d20e8f9c5aff238dc7f92c23b`. PostgreSQL integration, db:runtime, local Storage startup, and Photobook failure-propagation probe have passed. Photobook privacy/responsive E2E is in progress; Diary, recovery, sharing, later database and auth gates remain pending. No AC closed.


2026-12-17 quality checkpoint: exact-source CI #710 (run 50020422345) passed Photobook privacy/responsive E2E after the previously recorded DB/runtime, Storage, and failure-propagation gates. Diary privacy/conflict-safe responsive E2E is now running. Task acceptance criteria/status remain unchanged; Stage 05 is not DONE.


2026-12-17 quality checkpoint: exact-source CI #710 also passed Diary privacy/conflict-safe responsive E2E, isolated M01 database/asset recovery, Photobook sharing, test:database, auth:start, test:auth-env, and test:auth. test:auth-http is running. Acceptance criteria and task status remain unchanged; Stage 05 is not DONE.


2026-12-17 final CI checkpoint: Quality workflow #710 completed SUCCESS on exact source/test SHA 8d6bb3984927303d20e8f9c5aff238dc7f92c23b (workflow_dispatch, run 50020422345). All setup, lint/typecheck/unit/requirements/audits/build, general E2E, full PostgreSQL, Photobook and Diary privacy/responsive E2E, isolated M01 recovery, sharing, database/auth tests, and cleanup steps passed. No task AC or task status changed; broader Stage 05 P0 remains open.
<!-- SECTION:NOTES:END -->

