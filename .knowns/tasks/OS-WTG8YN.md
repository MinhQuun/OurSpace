---
id: OS-WTG8YN
title: Stage05.81 — verify recovery after saved canvas refresh failure
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - retry
  - recovery
createdAt: '2026-12-11T14:00:33.531Z'
updatedAt: '2026-12-12T14:29:50.985Z'
completedAt: '2026-12-12T14:29:50.985Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 AC-35
  - M01 AC-37
  - M01 AC-38
---
# Stage05.81 — verify recovery after saved canvas refresh failure

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Independent review noted that layout, transform and crop clear their pending command before awaiting onSaved; a thrown refresh may set pending again with no command. Determine reachability through actual editor entry points, add a targeted successful PATCH plus failed refresh regression, and ensure saved writes do not leave an unrecoverable pending state. Also verify recovery controls when the original element disappears.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A successful canvas PATCH followed by a failed canonical refresh leaves the command in a recoverable state with truthful save/refresh feedback.
- [x] #2 A pending command remains recoverable or provides an explicit resolution if its target element disappears.
- [x] #3 Authenticated regression covers layout, transform and crop where their supported entry points can reach the condition; record any unreachable path with evidence.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect detail.loadBook and editor dirty-state timing for each operation. Use controlled browser routing to allow the PATCH then reject the subsequent Book GET. Reproduce before changing behavior, fix any reachable stuck-pending state, then verify desktop/mobile and related tests. Separately test removal of the pending target and ensure an accessible resolution without discarding unsaved work. Re-run gates and seek independent review.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Reviewer observed pending refs cleared before awaiting onSaved while catch sets pending flags. detail.loadBook normally defers when advancedEditorDirty.current is true; asynchronous state/effect timing makes reachability uncertain. Controlled interception must establish actual behavior before claiming a defect or fix.

Controlled app E2E on desktop/mobile now intercepts crop PATCH, allows its real 200 commit, aborts the subsequent Book GET, verifies database zoom=1.9 and no crop Retry button remains, then Undo returns zoom=1.8. Both projects passed 2/2. This observed route did not reproduce a stuck pending crop state. Layout/transform refresh failure and disappearance recovery remain unverified; task stays in progress. The extended scenario required normal synthetic-owner budget-window advancement for edit/read and explicit reload after version-changing steps; default policies were not changed.

Commit 07c920bde2afad2f9d13861d88c492a1afa359c6 is pushed and remote master matches. Real authenticated collaboration regression now allows layout/transform PATCH 200, aborts the following Book GET and verifies no stranded Retry control, followed by successful reload and subsequent edits. Desktop passed 1/1 in 41.1s; collected terminal mobile session passed 1/1 in 40.2s. Targeted ESLint and git diff --check passed. Together with crop regression f36dc5b, all three supported save paths have failed-refresh browser evidence. Missing-target resolution remains open; independent review requested.

Independent reviewer confirmed two remaining issues at 07c920b: after another actor deletes an ambiguous command target, lease denial retains pending with no resolution; deferred loadBook fetch rejection has no visible feedback/recovery. The latter is now being corrected with refresh-specific state and a retry GET action, preserving dirty-state guards and confirmed mutation state. Extended browser checks require visible refresh failure and successful in-page refresh recovery for crop/layout/transform. No pass for the new change claimed yet.

The strengthened successful-PATCH/failed-GET recovery scenarios passed 4/4 in 2.1m (2 desktop and 2 mobile), covering crop, layout and transform in the actual authenticated app. Each asserts visible refresh-failure feedback, clicks the dedicated GET retry and verifies feedback clears; crop Undo restores original persisted crop. Independent reviewer approved the refresh fix scope. Typecheck, targeted ESLint and build passed. AC1/3 are verified for refresh recovery. AC2 remains open for peer-deleted pending target.

Refresh fix is committed and pushed as d4abfedc9b74fa930e4580cd486f016b115ed83d, remote verified. All local gates passed (lint, typecheck, unit247, requirements18, build111) plus 4/4 focused desktop/mobile browser cases. Missing-target resolution is now locally implemented for layout/transform/crop with explicit confirmation, clearing only that retained command and original target draft while preserving unrelated drafts/history. Reviewer approved source scope, conditioned on corrected browser results. Two initial fixture attempts were interrupted after identifying malformed regex replacement interpolation and missing role=canvas on the synthetic deletable layer; neither counts as verification. Corrected two-actor deletion scenario is running.

The corrected peer-deletion regression failed 2/2 at expected permission feedback. Trace showed lease POST503; PostgreSQL logs independently confirmed SQL raised photobook element lease denied. Root cause is mapLeaseDatabaseError reading only raw code while createDatabase converts SQLSTATE42501 to DatabaseUnavailableError.reason=denied. Current local change maps sanitized denied/invalid_input using existing databaseFailureReason. New two-case service regression exercises acquire/renew/release for both reasons, service suite37/37 PASS. Rebuilt app; desktop/mobile deletion recovery rerun active. AC2 remains unverified.

Final corrected two-actor deletion recovery scenario passed desktop/mobile 2/2 in 1.3m. It proves real committed response loss, peer deletion, denied Retry feedback, cancelled discard retaining pending, confirmed discard retaining another layer rotation draft, and canonical target removal after that draft resolves. Independent reviewer approved both recovery helper and sanitized lease mapping. Lint, unit249/249, requirements18/18, typecheck/build passed. All three task criteria checked; task in-review pending final-source acceptance/CI and broad Stage05 consolidation. Crop/transform discard branches have independent source review; the peer-deletion browser regression exercises layout.

Individual acceptance: reread3criteria and reviewed actual supported refresh/deletion paths. Authenticated layout/transform/crop regressions verify real PATCH200 followed by failedGET, visible refresh-specific feedback and dedicated successfulGET retry; no stranded mutationRetry is asserted. Real peer-deleted layout target verifies deniedRetry, cancelled/confirmed explicit resolution and preserved unrelated rotation draft. Crop/transform discard branches have independent source review, not falsely claimed browser disappearance coverage. Independent reviewer approved final helper/error mapping. Fresh M0124/24 and CI692SUCCESS on b2edd7c now satisfy pending committed-source gates, including both mainlibrary and collaboration scenarios on desktop/mobile. Task scope fulfilled; final Stage05 consolidation and new typography AC28 still open.
<!-- SECTION:NOTES:END -->

