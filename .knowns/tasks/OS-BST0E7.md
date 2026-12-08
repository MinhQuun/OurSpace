---
id: OS-BST0E7
title: Stage05.37 — M01 mobile resize handle touch target
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - advanced-editor
  - mobile
  - touch
  - e2e
createdAt: '2026-12-08T04:35:41.612Z'
updatedAt: '2026-12-08T05:11:06.225Z'
completedAt: '2026-12-08T05:11:06.225Z'
timeSpent: 0
spec: Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md
fulfills:
  - P0-M01-04
---
# Stage05.37 — M01 mobile resize handle touch target

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
The approved PB-07 mobile contract requires selection and sufficiently large resize handles. Keep the visual handle compact while expanding its interactive hit area to at least 44×44 CSS pixels. Verify that a touch beginning outside the visible dot can resize and persist Page geometry on mobile without changing the existing desktop drag or pan/move behavior.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The resize handle exposes an interactive hit area of at least 44×44 CSS pixels while its visible marker remains compact.
- [x] #2 Desktop mouse drag still resizes and persists the element layout.
- [x] #3 On a touch-enabled mobile browser, starting a drag outside the visible marker but inside the hit area resizes and persists the layout.
- [x] #4 Lint, typecheck, unit tests, requirement tests, production build, and focused desktop/mobile E2E pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Confirm the handle markup, pointer capture flow, and PB-07 mobile requirement.
2. Add a transparent 44×44 touch hit area while preserving the visible control size.
3. Add authenticated E2E proving a touch outside the visible dot persists a resize on mobile and mouse resize remains.
4. Run lint/typecheck/unit/requirements/build/E2E, audit changed files, update Build Report, commit and push to master.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented a 44×44 CSS-pixel transparent resize hit area with a compact 20px visible marker anchored inside the element. Authenticated desktop/mobile E2E proves mouse resize, touch beginning outside the visible marker, draft geometry change and persisted geometry. Root-caused the intermittent mobile test to starting the touch while the prior save was still pending; the test now waits for the Save Layout control to become enabled. Verification: lint, typecheck, Vitest 39 files / 199 tests, requirements 18/18, production build 108 routes, Photobook E2E 8 passed / 2 conditional failure probes skipped across desktop/mobile. Changed-file heuristic scan found no secrets or binary review items; full-history audit was not repeated.
<!-- SECTION:NOTES:END -->

