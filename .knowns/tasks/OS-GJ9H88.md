---
id: OS-GJ9H88
title: Stage05.63b — fence Photobook element transforms with leases
status: done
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
updatedAt: '2026-12-12T23:07:17.389Z'
completedAt: '2026-12-12T23:07:17.389Z'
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

Individual transform acceptance at 2b39a3f. AC1: current comprehensive PostgreSQL test checks legacy EXECUTE=false and fenced EXECUTE=true. AC2: inspected submitTransform's retained command/draft, acquire, 5s renewal and finally release, plus history branch acquire/renew/release. Current 22/22 browser run exercises transform save/history and committed-response retry with stable command/payload and a fresh lease. AC3: fresh synthetic runtime-role probe additionally rejected NULL lease and an unacquired token, accepted a leased rotation, checked zero lease rows after the transaction, then rejected a new command using the released token. Existing comprehensive test verifies receipt replay after release and rotation=15. AC4: complete desktop/mobile M01 22/22, lint/typecheck/unit247/requirements18/build111 and scoped pushed source verified.

Independent reviewer identified an additional selected-layer retry defect after the prior local acceptance. A transform retry used the original command for the server but updated the currently selected layer's local baseline and cleared its rotation draft. Source fix 3c9efbcdaf59d53dbce30aac1ff0fe6a27ce62de uses command.elementId and the retained history target. Targeted authenticated desktop/mobile E2E passed 2/2, lint/typecheck/build passed; reviewer and CI on the new source remain pending. Reopen task until that review and final evidence are complete.

Further independent review found that an intervening layer addition/reorder can change the rebased target layer order before a transform save. Pending history was created from stale canvasElements, and 3c9efbc retried using that stale history result. A local follow-up now updates pending history to savedLayerOrder computed from current.elements at rebase. This follow-up is uncommitted and requires a controlled concurrent-layer regression, full gates and independent review. REV-0036 remains OPEN.

Follow-up 597dd1a added the rebased layer order to pending history. Real authenticated desktop/mobile E2E appends an independent third layer after the local list is loaded, performs front transform, loses the committed response, retries and verifies DB target position 2, Undo 0 and Redo 2. Both projects passed. Independent reviewer confirmed the targeted correction at 597dd1a and requested a later independent-write check; CI #689 remains running.

Final individual acceptance: AC1/3 CI693 fullPostgreSQL verifies legacytransform EXECUTE denied, leasedsignature valid, missing/wrong/released leases rejected and receipt replay. AC2 current submitTransform keys lease/payload/baseline/draftcleanup to retained originaltarget and rebases history layerorder againstcanonicalelements; desktop/mobile retains otherlayerdraft and verifies peeraddedlayer Retry/Undo/Redo positions2/0/2 withoutlosingpeerchanges. AC4 freshM01 24/24 and requiredlocalgates pass; exact99224cd CI693 SUCCESS independentlyverified. Reviewer explicitly confirms REV0036 fixed onthiscommit. All4criteria accepted; broaderP0auditdoesnotinvalidate thisscopedtransformacceptance.
<!-- SECTION:NOTES:END -->

