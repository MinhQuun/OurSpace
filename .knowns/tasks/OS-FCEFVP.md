---
id: OS-FCEFVP
title: Stage05.53 — protect concurrent canvas transform and state edits
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - collaboration
  - canvas
  - conflict
createdAt: '2026-12-08T13:57:24.221Z'
updatedAt: '2026-12-12T09:14:19.146Z'
completedAt: '2026-12-12T09:14:19.146Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage05.53 — protect concurrent canvas transform and state edits

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Prevent rebasing canvas transform and visibility/lock commands onto a newer Page version when the same target fields have changed concurrently.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A fresh transform command checks the current target's rotation, layer order and lock state against the editor's base before rebasing; a changed or missing target is rejected with preserved draft and clear feedback.
- [x] #2 A visibility/lock command checks the current target's corresponding base state before rebasing; a stale command cannot silently overwrite another session's update.
- [x] #3 Two authenticated sessions exercise stale transform and state conflicts, unrelated object changes remain possible, retries retain their original command, and desktop/mobile E2E plus lint/typecheck/build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Reuse the authenticated current-Page target lookup and expectedVersion fence for transform and state; compare the relevant original fields before rebasing and retain local drafts on conflicts. Add deterministic two-session E2E for rotation and visibility conflict, run required checks, inspect diff, commit/push and update Build Report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
The editor compares canonical rotation, layer order and lock before rebasing transform; visibility and lock compare their base state before rebasing. The existing Page version fence handles a later write. The two-session desktop/mobile E2E passed 2/2 with stale rotation and visibility conflict, preserved local draft, and independent layout behavior. First E2E run exposed a stale rotation override after reverting a draft; clearing a draft restored to its base fixes the remote refresh, and the rerun passed. Lint, typecheck and production build passed. The full fresh PostgreSQL suite from Stage05.50 completed 92/92; it ran before this UI-only slice.

AC 3 remains open for an explicit retry-with-original-command regression. The successful browser tests verify the conflict cases and independent layout operation; they do not establish the full retry claim.

Follow-up desktop/mobile Playwright passed 2/2 after intercepting real transform and state HTTP responses after database commit, aborting their delivery, and clicking retry. Both retries send an identical command payload and the Page version increases exactly once for each command. Lint and typecheck passed. CI remains to be observed before task closure.

Individual acceptance 2026-12-12. AC1: submitTransform compares canonical rotation/layer-order/locked withbase beforeversionrebase, retainingdraftonconflict. AC2: submitElementState compares relevantbasehidden/locked fields; serverversionfencecovers laterinterleaving. AC3: currenttwo-account regression covers stale rotation/state denial, independentobjectwrites and committed-response-loss retries withsamecommandfields/newlease andexactlyoneversionincrement. Fullf1fec2aM01desktop/mobile22/22 passed andcompleteCI690 on084e444succeeded; independentreview confirmed subsequentretry/historyfixes. Allthreecriteriaaccepted; compatiblecolor/resizeAC28istrackedseparatelyinOS-AKZH4H andfinalstageCIremainsopen.
<!-- SECTION:NOTES:END -->

