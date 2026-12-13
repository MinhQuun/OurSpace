---
id: OS-797QGY
title: Stage05.63g — fence canvas element delete and restore with leases
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - object-lease
  - delete
  - restore
  - recovery
  - e2e
createdAt: '2026-12-09T08:19:14.923Z'
updatedAt: '2026-12-12T09:14:16.624Z'
completedAt: '2026-12-12T09:14:16.624Z'
timeSpent: 2762
parent: OS-0R24VX
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.4
---
# Stage05.63g — fence canvas element delete and restore with leases

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Close the remaining object-level mutation bypass found in the Stage 05.63 inventory: canvas element delete and undo/restore currently mutate a specific element without validating its session-bound lease. Require the same lease boundary as other object edits while preserving exact command receipt replay and recoverability.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Runtime cannot execute the legacy unfenced element delete/restore functions; the new database boundary requires a live matching actor/session/Page/element lease and hashes only the client token.
- [x] #2 Element deletion and undo/redo restoration acquire/renew/release the lease and preserve drafts/history on denial; accepted command receipt replay remains exact.
- [x] #3 Fresh PostgreSQL rejects missing/wrong/released leases and mismatched restore element IDs, accepts valid delete/restore writes, and verifies lease cleanup.
- [x] #4 Lint, typecheck, unit/requirements, build, focused PostgreSQL integration and desktop/mobile competing-editor regression pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect the current canvas delete/recovery SQL, service, API and Advanced Editor undo/redo path. Add additive token-hash wrappers that revoke runtime access to unfenced signatures, validate active actor/session/Page/element and release the lease transactionally. Forward tokens from delete and restore UI paths while keeping exact accepted command replay intact. Add fresh PostgreSQL ACL/negative-token/replay coverage and desktop/mobile competing-session regression; run all required gates, then commit/push with Stage/Related metadata.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented lease-fenced canvas element delete and restore. Full PostgreSQL integration suite passed (96 tests), focused recovery lease integration passed (1/1), unit suite 225/225, requirements 18/18, lint/typecheck/build passed; desktop/mobile competing-editor E2E passed 2/2. The full editor E2E exercised canvas delete/undo/redo successfully on both devices but continued to fail later in unrelated M02 media/page-access flows (429); rerun against the stale default DB also had 503, so the current-schema synthetic DB was used for focused E2E.

Individual acceptance 2026-12-12. AC1/3: reviewed0243 delete/restore token boundaries and current test_m01_photobook_element_delete_restore_requires_live_element_lease; legacy runtime privilegesfalse, wrongtoken/mismatchedrestoreelement denied, validdelete/restore, exactreceiptreplay withreplacementtoken, zero leftoverlease and one restored element/versionincrement. AC2: deleteCanvasElement plus historyrestore acquire/renew/release, retainhistory ondenial and recordonlyconfirmedwrites; service hashes leasecapability. AC4: fullf1fec2aDB104/104 and fullfreshM01 desktop/mobile22/22 passed; maineditor later4/4run again passed delete/undo/redo andexistingcompetingeditorregression. Previous staleDB/429 historicalblockers no longer apply. Independent source review covers these changes; finalnewsourceCI remainsseparate stagegate.
<!-- SECTION:NOTES:END -->

