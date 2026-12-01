---
id: OS-27AVS5
title: Stage04 - Viewer personal favorite control
status: done
priority: medium
labels: []
createdAt: '2026-11-27T06:22:58.492Z'
updatedAt: '2026-11-27T06:25:45.298Z'
completedAt: '2026-11-27T06:25:45.298Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Viewer personal favorite control

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Accessible favorite/unfavorite control for any readable media, independent of metadata draft; exact pending replay, conflict refresh and denied cleanup.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Readable media exposes personal toggle with current state and no metadata edit requirement.
- [x] #2 Pending replay/conflict/auth errors handled without discarding metadata draft.
- [x] #3 Lint/typecheck/build and desktop/mobile tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Dedicated favorite state/control avoids refreshing/remounting metadata editor. Aggregate both pending indicators for viewer exit guard. Browser tests toggle, lost response retry and metadata draft retention on desktop/mobile; shared regression tests.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
68dc0a2d08b1cebd1a2e8098c86c3929711972fa pushed exact remote SHA verified. lint/typecheck/build and desktop/mobile4/4 PASS1.2m. BuildReport Task04.52 documents test scope. Favorites filtering next.
<!-- SECTION:NOTES:END -->

