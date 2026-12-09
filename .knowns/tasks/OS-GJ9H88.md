---
id: OS-GJ9H88
title: Stage05.63b — fence Photobook element transforms with leases
status: in-review
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - object-lease
  - transform
  - e2e
createdAt: '2026-12-09T05:07:51.938Z'
updatedAt: '2026-12-09T09:22:02.773Z'
timeSpent: 386
parent: OS-0R24VX
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.4
---
# Stage05.63b — fence Photobook element transforms with leases

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Require a live session-bound element lease for rotation and layer-order changes in the Advanced Canvas, including save/retry and history replay. Preserve the current command receipt and Page version behavior.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The runtime cannot execute the legacy unfenced transform function; only the lease-token signature is executable.
- [x] #2 Transform save/retry and Undo/Redo acquire/renew/release the element lease and preserve unsaved transform state on denial.
- [x] #3 Fresh PostgreSQL rejects wrong/missing/released leases and permits valid transform plus idempotent replay.
- [x] #4 Desktop/mobile transform-save E2E and required validation gates pass before commit/push.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented migration 0235 and token forwarding/UI lease lifecycle for transform save and history replay. Fresh PostgreSQL focused integration passed wrong/missing/released-token denial, valid rotation and idempotent replay; lint/typecheck/unit tests/build passed; focused desktop/mobile Photobook editor transform-save E2E passed 2/2. Full editor E2E was separately attempted and currently returns HTTP 503 when adding a text element after transform checks; that text path remains open and is not part of this transform slice. No claim that Stage 05.63 parent or Stage 04 is complete.

Rechecked against the successful Stage 05.63h full editor E2E on desktop/mobile (2/2), which exercises transform save and history along with subsequent editor flows. The focused lease tests and project validation gates also passed in this checkpoint; transform E2E AC is satisfied.
<!-- SECTION:NOTES:END -->

