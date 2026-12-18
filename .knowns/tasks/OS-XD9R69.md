---
id: OS-XD9R69
title: Stage05.85 — verify resize gesture after canonical save refresh
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - e2e
  - ci
createdAt: '2026-12-12T09:11:43.199Z'
updatedAt: '2026-12-12T14:25:50.909Z'
completedAt: '2026-12-12T14:25:50.909Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-16
  - AC-72
---
# Stage05.85 — verify resize gesture after canonical save refresh

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
CI691 on f1fec2a failed desktop main editor waiting for resize layout PATCH after initial move. The detail GET waiter may match canonical preflight before post-save refresh, so the next handle measurement can race changing layout. Wait for completed save state, scroll the handle into view, and assert actual hit target before resize. Keep resize persistence assertions and verify current-source full E2E/CI.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Independent review identified SaveLayoutenabled is insufficient: actual GET may begin afterward when dirty-state guard clears. Strengthened synchronization now additionally polls rendered left/top/width/height against durable moved layout before scrolling/measuringhandle and checkingexacthittarget. Retains real pointergesture and persistedresize assertions. Awaiting fullE2E/currentCI.

Independent reviewer confirmed renderedleft/top/width/height versusdurablelayout polling addresses thesynchronizationconcern, then reviewedallfive changed source/test files with no blocker. Ready for scopedcommit afterfullM01terminalPASS; finalCIstilloutstanding.

Firstfreshfullrun exposed a second synchronization issue atshape layout afterstyle reload: snapshotfeedback reportsleasebusy. NewlyaddedstylepreflightGET can satisfy oldshapeStyleRefreshwaiter; testreload can then cancel clientlease release beforecompletion. Test now waits styleSavebuttonenabled (shapeStyleSaving clears only after awaitedrelease) before reload; same releasecompletioncondition addedtosaveStylehelper. This is separate from renderedgeometry wait needed forresize. Firstfullrun is failing, not accepted; rerun required afterterminal.

Reviewer corrected the proposed style button wait: unchanged values legitimately disable Save aftersuccess. Replaced it with enabled shape-color input (fieldset disabled while shapeStyleSaving, cleared only after awaitedrelease). Renderedgeometrypoll remains forresize. Evidence-map wording also tightened for AC06 sourceinvariants, AC24 pagepresence, AC36 same-login realtimeconnections, AC50 sourceroutereview and AC69 actualsource-survival lifecycle test.

First fresh full run terminal result: 22 passed, 2 failed, 2 intentional probe skips (8.4m). Both failures were library shape-layout waits after premature style reload, with lease-busy UI feedback; no final pass claimed. Corrected enabled-input wait and added exact AC25 rebase payload/count assertions. A new full run now uses fresh database ourspace_stage05_compat_final2; source runtime is unchanged from reviewed fixes.

Committed source b2edd7c79a94ff827aeab4c5c7a8ad634045d3f4 and remote verified. Corrected complete fresh M01 suite passed24/24 in3.0m with both library desktop/mobile cases passing, plus two intentional probe skips. Independent reviewer approved rendered geometry synchronization and identified the enabled style-input release wait used in the final source. CI692 is queued; this task remains in review until that run confirms the previous CI failure is resolved.

Committed b2edd7c verified remote master. Corrected rendered-geometry and post-style lease-release synchronization passed fresh M01 suite24/24 (12desktop12mobile) and CI692 run48957705976 SUCCESS incl desktop/mobile Photobook step, replacing failed691 evidence. Final Stage05 source pending separate text AC28 correction; this resize regression is green.

Individual acceptance: inspected task description/notes and persisted real pointer-resize assertions. Reviewed rendered-geometry polling and post-style release wait; independent reviewer approved these. Fresh database suite24/24 and exact committed-source CI692 SUCCESS prove the previously failing desktop/mobile resize path now passes on b2edd7c, with remote SHA verified. Task criteria fulfilled. Separate typography AC28 and whole-stage final-source gates remain tracked elsewhere; no stage completion claim.
<!-- SECTION:NOTES:END -->

