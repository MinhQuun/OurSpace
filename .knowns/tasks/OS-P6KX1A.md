---
id: OS-P6KX1A
title: Stage05.3 — M01 immutable Publish snapshot and role-aware Reader
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - published-reader
  - authorization
  - review-rev-0018
createdAt: '2026-12-03T07:56:20.169Z'
updatedAt: '2026-12-04T14:32:58.971Z'
completedAt: '2026-12-04T14:22:52.563Z'
timeSpent: 110160
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D06
  - D07
  - D08
  - AC-03
  - AC-12
  - AC-13
  - AC-46
---
# Stage05.3 — M01 immutable Publish snapshot and role-aware Reader

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the next M01 P0 vertical slice addressing REV-0018. Add an authenticated publish command with explicit authorization, persist an immutable snapshot of the Book and ordered Pages, expose list/detail projections that allow Owner/Editor Draft access and Viewer/Commenter access only to Published snapshots, recheck current resource/page ACL on every read, and provide a usable Reader entry point. Preserve current privacy-safe 404 behavior and do not expose live Draft content or private Page content through snapshot reads. Keep Page inheritance/override semantics aligned with D08; if the override mutation is not yet available, ensure the read projection is already deny-by-default for overridden/private pages and keep follow-on Page Manager work explicit.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Publish is an authenticated idempotent command that produces an immutable snapshot of the current Book and ordered Pages only when the actor is Owner or has the approved publish grant.
- [x] #2 Owner/Editor continue to receive only authorized live Draft detail; Viewer/Commenter can list and read only a Published snapshot and receive no Draft metadata/content.
- [x] #3 After source Page edits or grant revocation, the Published snapshot remains unchanged while current ACL is rechecked; inaccessible Books and Pages expose no content or identifying metadata.
- [x] #4 A browser-level Reader path exposes the correct Draft/Published view on desktop and mobile, and fresh PostgreSQL/API tests cover allow/deny, idempotency, snapshot immutability, and revocation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Derive exact behavior from M01 BRD PB-03/PB-04/PB-05 and AC-03/12/13/46, D06-D08 and DEC-01; preserve approved semantics. 2. Add additive SQL schema and SECURITY DEFINER publish/read/list projections with actor, role, publication snapshot, and Page ACL checks; grant no direct table access. 3. Add server service and authenticated HTTP publish route, ensuring only Owner or separately authorized Publisher can publish. 4. Wire accessible Reader UI for owner/editor Draft and shared Published access; ensure Viewer/Commenter never receive Draft metadata/content. 5. Add fresh randomized PostgreSQL/API tests for publish atomicity/idempotency, Viewer/Commenter allow, Draft deny, snapshot stability after source edits, grant revocation, and Page privacy. 6. Run focused + full lint/typecheck/unit/requirements/build/E2E/database checks; inspect scoped diff/secrets, commit and push task-sized slices, verify remote SHA, update Build Report, reread full current Findings before the next fix.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-03 source checkpoint: additive migration 0177 adds immutable publication snapshots, current Page inheritance/private ACL filtering, owner-only confirmed/idempotent publish, and role-aware Published list/detail projections. Added authenticated rate-limited POST /api/photobooks/{bookId}/publish, Owner Publish control, SQL regression assertions for Viewer denial before publish, snapshot stability after live Page mutation, private Page filtering, immutable rows, command replay and access revocation. Fresh randomized PostgreSQL test `MigrationIntegrationTests.test_m01_photobook_private_create_list_and_opening_page` passed 1/1; dedicated Photobook E2E passed desktop/mobile 2/2; Vitest 27 files/105 tests, lint, typecheck, requirements 17/17, production build all passed. Local full migration runner is blocked by existing checksum drift on legacy M02 migration 0161; no historical migration was edited or rerun. Verified 0175/0176 were present, applied only additive 0177 with its correct new checksum, then provisioned local runtime and ran E2E. Remaining: D07 separate publish permission for explicitly authorized Editors is not modeled yet; page override management UI, full Editor/Reader workflows and remaining M01 P0 are open. Keep task in progress; do not claim REV-0018 or M01 complete until the editor permission and all acceptance details pass independent/current CI checks.

2026-12-03 D07 follow-up pushed in 324c5afb50c744ab66a917b0b8562b8e710ab9eb. Additive migration 0178 adds can_publish (false by default) to Editor grants, owner-only confirmed/idempotent version-fenced permission toggle, and Publish authorization for active separately authorized Editors. Added authenticated rate-limited POST /api/photobooks/{bookId}/publish-permission and runtime function allowlist. Focused fresh PostgreSQL integration passed 1/1, covering no-grant denial, grant, revoke, replay idempotency, allowed publish while granted, and return to Viewer-only snapshot reads; full local lint/typecheck/Vitest 27/107/requirements 17/17/build passed. GitHub Quality gates run 47066997841 is pending. The user-facing sharing/permission management UI and D08 Page Manager remain follow-up work; keep task and Stage 05 open.



2026-12-04 regression follow-up: Extended the fresh PostgreSQL Published Reader integration test to publish a second synthetic Book, grant Commenter access, assert listing and detail contain only its Published snapshot, revoke the grant, and assert list/detail deny access afterward. Focused `MigrationIntegrationTests.test_m01_photobook_private_create_list_and_opening_page` passed (1/1, fresh randomized DB, 40.135s); `npm run lint`, `npm run typecheck`, and `git diff --check` passed. This is regression evidence for AC #2; it does not close REV-0018 or complete Stage 05.

2026-12-04 review-finding remediation: added migration 0189 to keep the Published Page projection stable across Draft delete/restore while preserving current book/Page ACL, and to require active Couple Space authorization for Editor publish-grant changes and publication inserts. The migration is not applied or tested locally; REV-0021 and REV-0023 are marked FIXED_PENDING_REVIEW, not verified. The full Stage05.3 task remains in progress.



2026-12-04 review-finding verification: all four acceptance criteria remain complete. Fresh PostgreSQL regressions passed for immutable Viewer snapshot stability through Draft Page delete/restore, private Page and Book-level ACL revocation, and the Published Reader integration; the successful Photobook privacy E2E also covers authorized Published reading and denial after revocation. Related Page Manager and realtime work continue as separate child tasks. See Docs/04_OURSPACE_REVIEW_FINDINGS.md latest status reconciliation.
<!-- SECTION:NOTES:END -->

