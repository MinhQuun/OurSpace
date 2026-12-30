---
id: OS-JNGNWX
title: Stage07.20 — M03 chronological previews and Discover picker isolation (REV-0112, REV-0113)
status: done
priority: medium
labels:
  - stage07
  - m03
  - review
createdAt: '2026-12-29T14:19:36.845Z'
updatedAt: '2026-12-29T14:28:14.602Z'
completedAt: '2026-12-29T14:28:14.602Z'
timeSpent: 0
---
# Stage07.20 — M03 chronological previews and Discover picker isolation (REV-0112, REV-0113)

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Follow-up to Stage 07 acceptance. Keep FP-01 ordered by instant and protect FP-14/15 filters from stale picker responses.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 FP-01 selects and returns the same five earliest visible plans across zones, handles all-day dates in viewer time, and breaks ties by ID.
- [x] #2 FP-14/15 filter and picker remain usable despite late failures on superseded picks.
- [x] #3 Regression tests, ego-browser checks and finding statuses recorded.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Cover both repros in M03 PostgreSQL and E2E. 2. Add an additive overview migration and isolate picker generation state. 3. Verify on temporary data with ego-browser and local gates. 4. Sync findings, commit, push and verify exact-SHA Quality.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration 0423 fixed the six-plan window on upgrade and fresh databases. Picker errors and cleanup now honor the active filter. ego-browser 1908px/390px and active vs stale 503 passed. 4/4 focused PostgreSQL, 40/40 M03 E2E, 417/417 Vitest, 21/21 requirements, lint, typecheck, build and Quality inventory passed. See Docs/ReviewFindings/History/2026-12-29.md#os-jngnwx.
<!-- SECTION:NOTES:END -->

