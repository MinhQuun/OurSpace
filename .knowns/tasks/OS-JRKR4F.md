---
id: OS-JRKR4F
title: Stage05.61 — coordinate Advanced Canvas pointer drags with leases
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - canvas
  - object-lease
createdAt: '2026-12-09T03:36:09.732Z'
updatedAt: '2026-12-11T09:20:44.751Z'
completedAt: '2026-12-11T09:20:44.751Z'
timeSpent: 2134
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.3
  - M01 §8.4
---
# Stage05.61 — coordinate Advanced Canvas pointer drags with leases

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Use the real M01 element lease client in Advanced Canvas pointer move/resize: wait for authorization before moving, show busy or denied feedback, renew held lease, and release after save/cancel/unmount. Preserve unsaved drafts and do not claim server-side layout-write fencing complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Pointer move and resize wait for an acquired object lease; busy, denied, or failed acquisition cannot change local layout and presents clear feedback.
- [x] #2 A long held drag renews before the 15-second expiry. Lost ownership stops movement and preserves the prior draft rather than committing an unauthorized write.
- [x] #3 Pointer up, cancel, no-move, and component unmount release or cancel the lease; a successful drag holds it through its layout save.
- [x] #4 Focused desktop/mobile two-session browser regression covers competing drags; lint, typecheck, build and related unit tests pass before a scoped commit/push with remote SHA.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect Advanced Canvas pointer and submit flow; add lease state and cleanup without changing manual field layout behavior. Run targeted tests and authenticated two-session browser regression, then commit/push and update Build Report. Follow with SQL layout-write fencing in the next slice.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented pointer drag/resize lease acquisition only after actual movement, buffered fast pointer-up until acquisition, 5s renewal, busy/denied feedback, cancel/multitouch/unmount cleanup, and release after layout save. Browser default fetch binding bug found by E2E and fixed. Additive migration 0232 extends lease from image/text to sticker/shape. Verified PostgreSQL lease contention/ACL test, desktop and mobile full photobook E2E (1 each), desktop/mobile two-session competing drag E2E (2), 45 Vitest files / 224 tests, 18 requirement tests, lint, typecheck, build 108 routes. Local default DB has historical checksum mismatch at migration 0161; isolated E2E DB and fresh integration DB passed. Server-side layout-write fencing remains next slice; Stage05/M01 P0 not signed off.

Implementation commit d3132f5e360fed9184c78cd506d550089b7f34a5 pushed to origin/master; git ls-remote verified exact remote SHA. UI lease contention and 5s renewal passed on desktop/mobile. Knowns task stays in-review pending broader Stage05 acceptance and next SQL write-fencing slice.

Individual AC review on 2026-12-11. AC1: movePointer waits for acquireDragLease before applyPointerPosition, and busy/denied/error branches clear the pointer and report feedback without layout mutation. AC2: the 5-second renewal timer calls stopDragAfterLeaseLoss, which restores drag.layout and prevents commit. AC3: finishPointer buffers acquisition, no-move and cancel call releaseDragLease, unmount releases activeDragLeases, and commitPointerDrag releases only in submitLayout.finally. AC4: inspected the two-session regression assertions for the renewal response, zero competing PATCHes, owner release, then one successful competing PATCH. It passed desktop 8.8s/mobile 10.2s in the verified 0255 full 22/22 run. The original d3132f5 implementation is an ancestor of current HEAD; current local lint/typecheck/unit247/build passed. This closes the pointer-coordination task's criteria.
<!-- SECTION:NOTES:END -->

