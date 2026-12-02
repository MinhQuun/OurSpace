---
id: OS-VYRWHC
title: M02 — Export full authorized media library (REV-0012)
status: in-progress
priority: high
labels:
  - stage04
  - m02
  - export
  - p0
  - review-rev-0012
  - authorization
createdAt: '2026-12-02T02:30:23.115Z'
updatedAt: '2026-12-02T03:36:18.672Z'
timeSpent: 0
parent: OS-XH806W
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D14
---
# M02 — Export full authorized media library (REV-0012)

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add a distinct asynchronous library-scope export for all currently downloadable originals in the actor's library, across albums and unassigned media, using a bounded snapshot and execution/delivery-time ACL checks.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 An authenticated library export request snapshots every currently downloadable media ID across albums and unassigned media, while excluding inaccessible media and rejecting oversized snapshots rather than silently truncating.
- [ ] #2 A library-scope job uses existing bounded worker, cancellation, progress, artifact, and delivery-time ACL revalidation; a library with more than 100 items is exported completely up to the existing 1,000-item technical package bound.
- [ ] #3 Gallery exposes the library export action and labels its job status correctly; HTTP, worker, and fresh PostgreSQL tests cover request validation, >100 items, scope and ACL behavior.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Reconcile REV-0012 with the approved M02 export contract and read the relevant Next.js route guide. 2. Add the library scope to the actor-scoped database request transaction with a bounded deterministic snapshot and no unauthorized item identities. 3. Pass the scope through the authenticated API/service/worker and expose a Gallery control. 4. Add PostgreSQL, HTTP, worker/UI tests for more than 100 items, album/unassigned coverage, ACL filtering, and delivery rechecks. 5. Run all relevant validation, document limitations/evidence, and push small commits to master without changing the reviewer-owned status.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Read Docs/04_OURSPACE_REVIEW_FINDINGS.md REV-0012, M02 BRD section 13.2, and the installed Next.js route-handlers guide. Implementation follows current media_ids array/artifact architecture and reuses its existing 1,000-item technical artifact bound; requests beyond that bound will be rejected, not truncated.

Implementation slice is in the worktree: authenticated library-scope request, actor-authorized deterministic snapshot across albums/unassigned media, API/service/worker/UI propagation, no client-supplied media identities, and explicit overflow rejection (no truncation). Fresh PostgreSQL integration passed for 105 items, album+unassigned inclusion, private partner exclusion, idempotency, and malformed client IDs; worker unit verifies all 105 IDs are packaged; live desktop/mobile E2E passed 4/4. Current existing technical ZIP bound is 1,000 media items and 500 MiB; requests above 1,000 are rejected. This means REV-0012 remains OPEN and this task remains in progress until the full library scope no longer depends on that limit.



2026-12-02 capacity follow-up (REV-0012 still OPEN): migration 0169 raises library job/artifact item capacity from 1,000 to 65,534 media, the ZIP32 maximum with one manifest entry; selection remains 100 and album remains 1,000. Worker and fresh PostgreSQL integration regression now package/snapshot 1,005 items across album and unassigned media, with private partner media excluded. UI states the 65,534-item and 500 MiB technical ceilings; requests beyond are rejected, never silently truncated. `npm run lint`, `npm run typecheck`, `npm run build`, `npm test` (25 files/91 tests), `npm run test:requirements` (11/11), focused fresh DB integration (1/1), Python compilation and diff check passed. Playwright emitted PASS for all 4 desktop/mobile cases; process hung after the final case during teardown and was manually interrupted (no clean runner exit). Remaining: library snapshots are still held as a bounded-by-ZIP32 UUID array, worker does not paginate DB snapshots, and exports above ZIP32 count/500 MiB are rejected; do not close REV-0012 or claim M02 P0.
<!-- SECTION:NOTES:END -->

