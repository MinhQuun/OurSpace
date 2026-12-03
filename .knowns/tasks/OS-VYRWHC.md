---
id: OS-VYRWHC
title: M02 — Export full authorized media library (REV-0012)
status: done
priority: high
labels:
  - stage04
  - m02
  - export
  - p0
  - review-rev-0012
  - authorization
createdAt: '2026-12-02T02:30:23.115Z'
updatedAt: '2026-12-03T07:56:48.004Z'
completedAt: '2026-12-03T05:16:51.380Z'
timeSpent: 99499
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
- [x] #1 Library requests create a durable normalized snapshot of every currently exportable media item across albums and unassigned media, with no client-supplied IDs, silent truncation, or fixed total item-count ceiling.
- [x] #2 Worker processes the snapshot with keyset pagination and bounded memory, producing as many integrity-checked archive parts as needed when per-part ZIP32/500 MiB bounds are reached; every item is exported or counted as skipped after execution-time ACL checks.
- [x] #3 Part artifact persistence and retry are idempotent; progress reports whole-job requested/exported/skipped counts, and each part's delivery rechecks the current actor's permission for all included media.
- [x] #4 Gallery shows all downloadable parts for a completed library job and accurate lifecycle/progress on desktop and mobile; selection/album behavior remains unchanged.
- [x] #5 Fresh PostgreSQL tests cover >1000 items, album+unassigned scope, partner-private exclusion, pagination, multi-part completion, retries/ACL revocation and delivery denial; worker/HTTP/E2E plus lint/typecheck/unit/requirements/build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Treat the prior 0168/0169 implementation as partial and read REV-0012 and approved M02 BRD 13.2 (no product file/quota cap). 2. Replace library UUID-array snapshots with durable normalized job items and keyset page functions; keep selection/album behavior unchanged. 3. Add idempotent per-part artifact persistence and ACL delivery projection, with a whole-job terminal state only after every snapshot item is accounted for. 4. Make the worker page through the snapshot and emit bounded ZIP32 parts capped at the existing per-artifact byte bound; stream one part at a time so the total library is not limited by ZIP32/500 MiB. 5. Update API/service/UI to expose all parts and accurate totals. 6. Verify large paginated snapshots, >1,000 media across albums/unassigned and private exclusion, retries, revocation, desktop/mobile, all checks; update report, commit/push task slices, do not edit reviewer-owned findings or claim Stage04/P0 complete.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Read Docs/04_OURSPACE_REVIEW_FINDINGS.md REV-0012, M02 BRD section 13.2, and the installed Next.js route-handlers guide. Implementation follows current media_ids array/artifact architecture and reuses its existing 1,000-item technical artifact bound; requests beyond that bound will be rejected, not truncated.

Implementation slice is in the worktree: authenticated library-scope request, actor-authorized deterministic snapshot across albums/unassigned media, API/service/worker/UI propagation, no client-supplied media identities, and explicit overflow rejection (no truncation). Fresh PostgreSQL integration passed for 105 items, album+unassigned inclusion, private partner exclusion, idempotency, and malformed client IDs; worker unit verifies all 105 IDs are packaged; live desktop/mobile E2E passed 4/4. Current existing technical ZIP bound is 1,000 media items and 500 MiB; requests above 1,000 are rejected. This means REV-0012 remains OPEN and this task remains in progress until the full library scope no longer depends on that limit.



2026-12-02 capacity follow-up (REV-0012 still OPEN): migration 0169 raises library job/artifact item capacity from 1,000 to 65,534 media, the ZIP32 maximum with one manifest entry; selection remains 100 and album remains 1,000. Worker and fresh PostgreSQL integration regression now package/snapshot 1,005 items across album and unassigned media, with private partner media excluded. UI states the 65,534-item and 500 MiB technical ceilings; requests beyond are rejected, never silently truncated. `npm run lint`, `npm run typecheck`, `npm run build`, `npm test` (25 files/91 tests), `npm run test:requirements` (11/11), focused fresh DB integration (1/1), Python compilation and diff check passed. Playwright emitted PASS for all 4 desktop/mobile cases; process hung after the final case during teardown and was manually interrupted (no clean runner exit). Remaining: library snapshots are still held as a bounded-by-ZIP32 UUID array, worker does not paginate DB snapshots, and exports above ZIP32 count/500 MiB are rejected; do not close REV-0012 or claim M02 P0.



2026-12-02 scalable library export implementation checkpoint (REV-0012 pending independent review): added migration 0172 with normalized durable snapshot rows, keyset paging and bigint job progress; library scope now avoids a total item/byte ceiling and uses multiple ZIP32 parts capped per artifact. Worker processes pages, persists each part/checkpoint idempotently, and delivery rechecks actor ACL for every included original. Gallery lists all unexpired parts. Validation: npm lint, typecheck, build, Vitest 25 files/92 tests, requirements 11/11, py_compile, local PostgreSQL migration plus 4 focused migration tests (including 1,005 items, album/unassigned scope, private partner exclusion, two-part completion/retry, revoked access denial), desktop/mobile E2E 4/4 at 390px/1280px, changed-source secret scan 12 files/0 findings, and git diff --check passed. `npm audit --omit=dev --audit-level=high` remains unverified because the npm audit endpoint was unreachable. Implementation is ready for independent review; do not modify the reviewer-owned findings file.



Revalidated on current HEAD: `python scripts/integration_db.py MigrationIntegrationTests.test_m02_library_export_snapshots_all_downloadable_media_across_albums` passed 1/1 in 11.578s on a fresh disposable PostgreSQL DB. Verified 1,005 authorized media IDs across albums/unassigned scope, partner-private exclusion, 200-row keyset pages, two artifact parts, exact completion retry, aggregate progress, revoked-source artifact denial, no direct snapshot table SELECT, and legacy request signature rejection. This remains DB evidence; live Storage bytes/large-library browser delivery are separate evidence and independent review remains pending.

2026-12-03 independent continuation evidence: fresh randomized DB tests for full-library pagination, variant/artifact ACL/expiry, and bounded cleanup passed 3/3; desktop/mobile media export UI passed 4/4 at 390px/1280px; live PostgreSQL + private Storage + worker + authenticated HTTP artifact suite passed 3/3; private Storage integration passed 6/6; targeted cleanup runner tests passed 4/4. Current master Quality gates run also passed lint/typecheck/unit/requirements/history audit/npm audit/build/general E2E/full DB suite/DB runtime/Storage/database/auth-environment/auth tests and was executing the final auth HTTP suite at the time of this note. These are implementation/evidence task completions only; reviewer-owned Docs/04 statuses remain unchanged and must not be claimed closed.
<!-- SECTION:NOTES:END -->

