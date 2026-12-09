---
id: OS-PSYPXN
title: Fix intermittent Photobook mobile touch resize E2E failure
status: done
priority: high
labels:
  - m01
  - photobook
  - e2e
  - playwright
  - mobile
createdAt: '2026-12-09T00:19:40.900Z'
updatedAt: '2026-12-09T02:18:36.316Z'
completedAt: '2026-12-09T02:18:36.316Z'
timeSpent: 0
---
# Fix intermittent Photobook mobile touch resize E2E failure

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
The mobile Photobook Playwright test receives a successful layout PATCH but persisted width is unchanged after touch resize. Root-cause and stabilize the touch interaction/setup while retaining a persisted geometry assertion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Before the mobile touch resize, the selected element is positioned so the resize gesture has room inside the mobile viewport.
- [x] #2 The test still verifies the touch resize increases and persists element width.
- [x] #3 Focused mobile Playwright E2E passes in an environment with its media/realtime services available.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Reproduce the failing mobile test and inspect touch coordinates relative to the viewport and resize handle. 2. Adjust the test interaction/setup so the touch drag remains within the mobile viewport and causes a measurable width increase. 3. Rerun the focused mobile test and inspect the diff.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Reset the element X position to 0 and await its successful layout PATCH plus refresh before the touch gesture, keeping the resize handle inside the mobile viewport while preserving the persisted-width assertion. Validation: ESLint and TypeScript passed. A local focused E2E attempt stopped before resize because media placement returned 503 while the realtime editor reported a connection failure; the CI log's original width assertion therefore could not be reproduced locally.



Current verification (2026-12-09): `npm run build`, ESLint, `tsc --noEmit`, and `git diff --check` pass. The mobile E2E now reaches and passes the persisted touch-resize assertion and the canvas layer tools. It then encounters a 503 or a stalled response while adding a text element, so the full scenario is not yet green.



CI confirmation: GitHub Actions verification run #676 succeeded after commit 1a236e1 was pushed to origin/master.
<!-- SECTION:NOTES:END -->

