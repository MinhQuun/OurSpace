---
id: OS-TD7CCM
title: Stage05.63a — fence Photobook image crop writes with element leases
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - object-lease
  - crop
  - e2e
createdAt: '2026-12-09T05:03:42.130Z'
updatedAt: '2026-12-11T09:22:09.517Z'
completedAt: '2026-12-11T09:22:09.517Z'
timeSpent: 43
parent: OS-0R24VX
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.4
---
# Stage05.63a — fence Photobook image crop writes with element leases

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Require a live session-bound element lease for image crop writes from Advanced Canvas through the PostgreSQL boundary. Preserve exact command replay after lease release, reject wrong token, and keep the unsaved crop draft on busy or failed save.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The runtime role cannot execute the legacy unfenced crop function and can execute only the lease-token signature.
- [x] #2 Advanced Canvas crop Save and retry acquire, renew and release the element lease while preserving the draft on denial/failure.
- [x] #3 Fresh PostgreSQL proves wrong token denial, valid leased crop write, and idempotent accepted-command replay.
- [x] #4 Desktop/mobile crop E2E, lint, typecheck, unit tests and build pass before commit/push.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Verified 2026-12-09: crop Save sends a fresh lease token, renews every 5 seconds during the write, releases in finally, and preserves draft on lease denial. Fresh PostgreSQL integration passed wrong-token denial, valid crop write, idempotent retry after release, and runtime privilege checks. Photobook editor E2E passed desktop/mobile 2/2. service.test 28/28, lint, typecheck, build (108 routes), Python compile, diff check passed.

Individual crop acceptance reviewed against current source. AC1: the comprehensive lease integration asserts runtime EXECUTE is false for the old eight-argument signature and true for the fenced nine-argument signature. AC2: submitImageCrop stores the command before acquisition, keeps crop drafts/pending command on busy or error, renews every five seconds, sends the lease token, and releases in finally. Retry reads the retained command. AC3: the fresh comprehensive lease test passed again in the 2/2 run, including wrong-token rejection, valid crop zoom=2 and accepted-command replay using a different token. AC4: the full authenticated editor scenario in the completed 0255 run passed on desktop/mobile and asserts persisted crop 1.8/-0.25/0.4 before and after reload, unchanged media/variant identity and published crop. Current lint/typecheck/unit247/build passed. The original scoped implementation is already in master.
<!-- SECTION:NOTES:END -->

