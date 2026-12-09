---
id: OS-7HRAJG
title: Stage05.57 — verify dirty canvas drafts block Page navigation
status: in-review
priority: high
labels:
  - stage05
  - m01
  - p0
  - review-rev-0033
  - canvas
  - draft
  - navigation
  - desktop
  - mobile
createdAt: '2026-12-09T02:21:40.921Z'
updatedAt: '2026-12-09T02:26:29.215Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §5.8
  - M01 §5.10
  - M01 §14.3
---
# Stage05.57 — verify dirty canvas drafts block Page navigation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
The parent editor already contains a Page-selection guard added after the last review. Add an authenticated regression that proves Page Manager clicks cannot unmount the Advanced Editor with an unsaved canvas draft, preserve the draft and message, and allow navigation after saving or clearing it. Review every state-replacing Page selection entry point and fix any uncovered path.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Page Manager blocks selecting a different Page while the Advanced Editor reports an unsaved layout, transform, text, or state draft, and gives clear feedback without discarding it.
- [x] #2 After the draft is saved or reverted, Page navigation succeeds and displays the selected canonical Page.
- [x] #3 Authenticated desktop and mobile regression covers a dirty draft, blocked navigation with preserved draft, and navigation after save/clear; lint, typecheck, build and relevant tests pass.
- [x] #4 Current state-replacing Page selection paths are reviewed; any uncovered path is guarded before unmounting a dirty editor.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect all selected Page mutation paths and existing dirty-state callback wiring. 2. Verify the current guard from commit aa43427 and identify uncovered Page selection paths. 3. Add desktop/mobile two-Page E2E proving dirty canvas draft survives blocked navigation and saved/cleared draft permits navigation. 4. Run relevant tests plus lint/typecheck/build, inspect diff and secret exposure, commit with Conventional Commit scope and Stage/Related trailers per Goal, push to origin/master, verify remote SHA, update Build Report, reread current Review Findings.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Verified the guard already exists in commit aa43427: all Page Manager selection sources call the guarded onSelectPage callback; authenticated Book refresh returns early while the Advanced Editor is dirty. Extended the PB-08 regression to create a second dirty layout at 390px, attempt Page 2 navigation, verify Page 1 and the unsaved X=22 draft remain, then save and navigate. `npx playwright test --config playwright.media.config.ts e2e/photobook-ui.spec.ts --grep 'Photobook PB-08 template library previews and creates a persisted Page'` passed 2/2 (desktop/mobile); `npm run lint`, `npm run typecheck`, `npm run build` (108 routes) and `git diff --check` passed. Awaiting task-scoped commit/push.

Reviewed every selectedPageId write: Page Manager creation/template auto-selection and manual navigation funnel through the same guarded onSelectPage callback; authenticated Book refresh also has early and post-response draft guards. Reader page-turn state selection is only available to non-editing Published readers. No uncovered dirty-editor unmount path was found.
<!-- SECTION:NOTES:END -->

