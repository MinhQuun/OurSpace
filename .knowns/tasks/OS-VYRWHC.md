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
updatedAt: '2026-12-02T03:20:43.102Z'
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
<!-- SECTION:NOTES:END -->

