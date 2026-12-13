---
id: OS-T122VZ
title: Stage05.80 — preserve crop Undo history through ambiguous retry
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - retry
  - crop
createdAt: '2026-12-11T13:58:00.383Z'
updatedAt: '2026-12-12T14:29:12.322Z'
completedAt: '2026-12-12T14:29:12.322Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 AC-21
  - M01 AC-38
---
# Stage05.80 — preserve crop Undo history through ambiguous retry

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Retain the original crop Undo snapshot across an ambiguous save and Retry. Independent review originally hypothesized canonical replacement while pending, but the application dirty-state guards defer that replacement. Verify the supported flow instead: a second authenticated tab changes canonical Page content, the pending editor retains its draft, Retry confirms the command, and Undo/Redo preserve the peer change. Include explicit recovery when the target is no longer available.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Crop Retry retains the original pre-command snapshot and shows feedback if its target disappears.
- [x] #2 Desktop/mobile regression and required gates pass, and independent review confirms the final source.
- [x] #3 After a crop commits but its response is lost, a second authenticated tab changes canonical Page content. The pending editor defers that refresh and retains its crop draft. Retry confirms the original command, and Undo/Redo restore the original crop while preserving the second tab's change.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Keep the original crop snapshot. Verify the supported application path with an authenticated second tab creating another layer after the crop response is lost. Assert the pending editor defers canonical replacement, Retry succeeds, Undo/Redo restore the original crop, and the peer-created layer remains unchanged. This tests the actual dirty-state refresh guard; arbitrary prop replacement is outside the app entry points. Verify desktop/mobile, independent review, and record source evidence.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Initial local implementation stores CanvasSnapshot before in the pending crop command and gives feedback when the original image no longer exists. Static lint/typecheck/build passed; full M01 E2E is running. Independent reviewer notes detail.tsx ordinarily defers remote refresh while advancedEditorDirty is true, so reachability of the reported refresh race requires a controlled test rather than assumption. No red/green claim or task completion yet.

At 0afc456, authenticated desktop/mobile editor scenario now commits a changed crop, drops the response, retries the same command, then verifies database crop zoom through Undo 2→1.8, Redo 1.8→2 and Undo 2→1.8. Both projects passed 2/2 after a synthetic-owner-only edit-budget checkpoint before the following operations. This does not force an intervening canonical refresh, and missing-target retry accessibility remains open under OS-WTG8YN. Keep AC2/3 unverified pending targeted refresh proof and review.

Independent reviewer confirmed original AC2 assumed canonical Page props could be replaced while crop was pending, but loadBook guards both request start and setBook. Clarified the self-authored task criterion to verify actual supported deferred synchronization after a second authenticated tab changes the canonical Page. User scope remains safe crop retry/history and concurrent-edit preservation. The second tab shares the owner's authenticated session; this is not a separate-account test. First fixture attempt selected an existing legacy sticker; corrected to identify the new sticker from its POST request elementId. Current two-project run active.

2026-12-12: independent reviewer approved the final deferred-refresh regression, including exact peer-created sticker identity, deferred visibility, retained 200% crop draft, post-Retry synchronization, durable Retry/Undo/Redo/Undo crop values and unchanged full peer sticker object. Complete M01 browser directory passed 22/22 in 3.1m (desktop 11, mobile 11; two intentional failure-probe skips), log .local/stage05-crop-peer-full-e2e.log. Targeted ESLint and typecheck passed. Source committed as084e444725c8b5ee6fdf666d8d1b4c58f7f16500. AC1 and AC3 accepted; AC2 final-source gate/CI evidence remains pending. Missing-target resolution source was separately approved at409cfdc; browser disappearance coverage is layout, with crop branch source review.

Individual acceptance after rereading all3criteria: independent reviewer confirmed original crop snapshot retention, exact same-command Retry, deferred peer refresh and unchanged exact peer sticker through Undo/Redo. Full fresh M01 on committed b2edd7c passed24/24 including mainlibrary crop scenario on desktop/mobile; CI692 SUCCESS includes all gates and bothproject crop flow. Missing-target feedback/explicit resolution received independent source review at409cfdc; actual peer-deletion browser case is layout, not a falsely claimed crop disappearance test. AC2 final committed-source/CI condition is now evidenced; all task criteria fulfilled. Whole-stage final-source revalidation remains tracked separately.
<!-- SECTION:NOTES:END -->

