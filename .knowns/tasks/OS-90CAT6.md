---
id: OS-90CAT6
title: Stage04 review fix — prevent orphaned M02 library export parts
status: done
priority: high
labels:
  - stage04
  - m02
  - review-fix
  - export
  - storage-cleanup
createdAt: '2026-12-03T14:05:08.732Z'
updatedAt: '2026-12-05T06:54:31.217Z'
completedAt: '2026-12-05T06:54:07.010Z'
timeSpent: 0
spec: Docs/04_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - REV-0017
---
# Stage04 review fix — prevent orphaned M02 library export parts

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Resolve REV-0017: if a library-part Storage upload succeeds but SQL checkpoint cannot commit due to revoked authorization or lost lease, terminalize the active job and remove only an artifact that database state proves is unreferenced. Preserve objects whenever checkpoint commit/reference state is ambiguous. Add unit and fresh PostgreSQL/Storage regression evidence.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 When library-part checkpointing fails after Storage upload, the worker marks an active job failed and removes the uploaded object only after a database guard proves no checkpoint/artifact references that exact key; if DB state is unavailable/ambiguous, the object is retained.
- [x] #2 Regression tests cover authorization revocation after upload, failed-job terminalization, exact object-reference fencing, no deletion after committed checkpoint/lost response, and preserve existing cancellation race behavior.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Re-read REV-0017 and current worker/migration/tests. 2. Add an additive cleanup authorization function restricted to terminal failed/cancelled jobs and exact unreferenced object keys. 3. On failed library-part checkpoint, fail the job then query that guard and remove the uploaded object only when the guard proves it unreferenced; otherwise retain it. 4. Add worker regression for non-cancelled rejection and PostgreSQL regression for terminalization/reference fencing. 5. Run unit, lint/typecheck, build, integration and Storage tests where available; push task-sized source commit, verify CI, update Build Report, reread full Findings.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented additive migration 0183 with durable orphan-part cleanup candidates, exact object-reference guards, leased claim/finish cleanup functions, and a persistent last_lease_token fence. Worker now terminalizes an active library export only when its last lease matches and leaves failed/cancelled unreferenced part objects queued for cleanup; cleanup_media_exports handles deletion and retry/release. Added worker lost-response and revoked-authorization tests, operator cleanup retry tests, and a fresh PostgreSQL integration that revokes a shared media download grant after job claim/upload point, verifies the library checkpoint is rejected and job becomes failed with a queued orphan, confirms committed/cancelled paths are fenced, then claims/finishes cleanup. Local verification: npm run lint/typecheck/build, npm test 27 files/115 tests, requirements 18/18, Python compile, focused fresh PostgreSQL migration integration 1/1 all pass. CI pending after push.

2026-12-05 CI verification: the current-head Quality workflow run 493 succeeded on 1211ac037e91d6be7dad7b28be8c2c9a31529f45, including full PostgreSQL/runtime/Storage/database and authenticated HTTP checks. The task's two acceptance criteria were already checked, and its fresh PostgreSQL/Storage regression and worker tests are present at this head. Marked done based on current-head CI evidence; this closes the Stage04 task queue item. Reviewer-owned REV-0017 status remains controlled by Docs/04 and is not changed here.
<!-- SECTION:NOTES:END -->

