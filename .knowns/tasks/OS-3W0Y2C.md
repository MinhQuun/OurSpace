---
id: OS-3W0Y2C
title: Stage05.63f — allow leased recovery of locked Photobook layers
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - object-lease
  - element-state
  - recovery
  - e2e
createdAt: '2026-12-09T06:45:40.243Z'
updatedAt: '2026-12-12T09:11:13.465Z'
completedAt: '2026-12-12T09:11:13.465Z'
timeSpent: 5211
parent: OS-0R24VX
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.4
---
# Stage05.63f — allow leased recovery of locked Photobook layers

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Preserve the layer lock's edit restrictions while allowing an authorized editor to acquire the element lease needed to unlock or change visibility of a locked layer. Keep idempotent request arguments stable when a retry obtains a fresh lease token.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A locked canvas layer can acquire an authorized lease to change its lock/visibility state, while other content mutations remain denied until unlocked.
- [x] #2 Successful state, transform, and layout writes release their matching lease transactionally; PostgreSQL integration verifies no active lease remains and a subsequent editor can acquire it.
- [x] #3 Retry preserves stable command arguments and idempotency identity while obtaining a fresh lease token.
- [x] #4 Lint, typecheck, unit/requirements tests, production build, focused PostgreSQL integration, and desktop/mobile full editor E2E pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Reconcile the fresh-schema E2E failures against the lease and locked-element triggers. Relax only the lease-acquisition/renewal eligibility check so lock state can be repaired; retain trigger/database mutation protection for other operations. Verify a currently locked element can acquire a lease and be unlocked, then run the existing desktop/mobile layer lifecycle regression. Update idempotent retry assertions to compare stable command fields while expecting a fresh lease token. Run fresh PostgreSQL integration, unit/requirements, lint/typecheck/build and focused desktop/mobile E2E, then commit and push with exact Stage/Related body.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Verified in current workspace: lint/typecheck/build pass; Vitest 45 files/225 tests; requirements 18/18; PostgreSQL integration for exclusive leases and locked element state passed 2/2; full Photobook editor E2E passed desktop and mobile (2/2).

All four acceptance criteria were re-checked after code changes and passed locally; the task will move to in-review after source and Build Report commits are pushed to origin/master.

Completed and pushed. Source commit ae2c2c78524a193117e4cea96dc675950bf85fe3; Build Report commit 05c8c0e9b6491a7ad2d3a8b01d1afd83e82a0d0d. Both are on origin/master with matching remote SHA. All acceptance criteria passed locally; CI and independent review remain separate evidence.

Individual acceptance 2026-12-12. AC1: inspected locked-layer eligibility change0239 with mutation restrictions retained; current state integration locks/hides then reacquires authorized lease and unlocks/unhides. AC2: 0240 and current layout/transform wrappers delete only the actor/session/token lease transactionally; exclusive-lease integration checks zero matching row and subsequent competing acquisition. AC3: current authenticated response-loss regression explicitly compares stable state/layout/transform command payloads while fresh lease tokens differ; version advances once. AC4: f1fec2a full PostgreSQL104/104 and full desktop/mobile M01 22/22 passed, prior complete CI690 succeeded. Source independently reviewed througha35a17a and later fixes throughf1fec2a. This accepts the locked-layer recovery task without closing pending AC25/28/final CI.
<!-- SECTION:NOTES:END -->

