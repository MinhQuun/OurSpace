---
id: OS-MYWGB6
title: Stage04 — Gallery timezone follows account preferences
status: done
priority: medium
labels: []
createdAt: '2026-11-28T16:50:24.006Z'
updatedAt: '2026-11-29T01:10:21.011Z'
completedAt: '2026-11-29T01:10:21.011Z'
timeSpent: 0
---
# Stage04 — Gallery timezone follows account preferences

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Gallery defaults to loaded account timezone, preserves explicit override and Clear All returns to account timezone.
- [x] #2 Uploaded timestamps use existing account formatter and saved zones outside preset list remain selectable.
- [x] #3 Real account preference browser fixtures pass desktop/mobile with lint/typecheck/build; commit pushed.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Use existing usePreferences context; nullable zone override avoids async preference overwrites. Seed UTC preference in real browser fixture and verify default/clear behavior; format displayed timestamps with same context.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/build PASS; desktop/mobile4/4 PASS3.0m. Commit39a0a3f32f22d2dfed700e4323f79d30fbbecd5a pushed and origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

