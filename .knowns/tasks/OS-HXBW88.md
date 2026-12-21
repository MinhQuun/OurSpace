---
id: OS-HXBW88
title: Stage05.64g — Fence collaboration writes by document generation
status: done
priority: medium
labels: []
createdAt: '2026-12-09T14:14:49.288Z'
updatedAt: '2026-12-18T10:04:25.811Z'
completedAt: '2026-12-18T10:04:25.811Z'
timeSpent: 321
---
# Stage05.64g — Fence collaboration writes by document generation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB-11 / UC-M01-12 prerequisite. Bind authenticated WebSocket writes to the generation loaded at connection time so restore can reject old pending updates.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Check expected generation transactionally under the existing Page collaboration advisory lock.
- [x] #2 Runtime cannot bypass the fence through legacy apply/store functions.
- [x] #3 WebSocket connections carry their authorized generation and reject writes after it changes.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add generation boundaries in PostgreSQL and transport, keep epoch-one callers compatible, then verify stale generation denial and normal two-client collaboration.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Fresh DB generation regression passed and real two-provider WS regression proved stale-generation closure and no persistence. Desktop/mobile full realtime scenario passed 2/2 using the runtime role after fixing three ambiguous publish selectors. Lint, typecheck, 227 unit tests, 18 requirements checks and build passed. This prerequisite does not implement restoring snapshot content, collaboration-history reset or the restore UI.

Generation write fence accepted. Review History 2026-12-10 batch 4 covered 8d3c242c. Checked 0246 and 0247 and the WebSocket generation check at connect and persist. test_m01_collaboration_generation_fence checks the runtime cannot execute either legacy function, stale tickets and writes fail, replay is idempotent and a new generation can save. The generation comparison runs under the Page advisory transaction lock. The two-client WebSocket probe reported staleGenerationBlocked and revokedWriteBlocked. Verified against Quality #718 on 49c74e89f82b09fe57e6247ea1ed3036cf873e03 (run 50267199371). Acceptance is limited to this task.
<!-- SECTION:NOTES:END -->

