---
id: OS-XQ93CD
title: Stage04 - Permission-aware metadata editor UI
status: done
priority: medium
labels: []
createdAt: '2026-11-26T15:39:59.840Z'
updatedAt: '2026-11-26T23:57:34.713Z'
completedAt: '2026-11-26T23:57:34.713Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Permission-aware metadata editor UI

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Viewer title/description form gated by current edit context; exact version and idempotent pending command; explicit conflict reload; current data refresh after save and gallery synchronization.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Only editable media shows title/description form with current version/Space; save updates viewer and gallery.
- [x] #2 Uncertain response retries same command/body; conflict offers explicit reload without silent overwrite; denial clears data.
- [x] #3 Desktop/mobile real backend tests verify edits, uncertain replay and conflict behavior; lint/typecheck/build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Dedicated MetadataEditor component with immutable pending payload and canonical server version. Parent updates detail/gallery after reread. Error states for conflict/body limit/permission/network. Test actual PATCH committed then response lost, plus concurrent DB version update.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
e301722c398c006194713755d49a8098aa2776f9 pushed; remote SHA verified equal. Lint/typecheck/build PASS; actual desktop/mobile2/2PASS42s edit/retry after committed-but-lostresponse/oneaudit/conflict reload/arrow cursor. Resumed after approval review credits restored. Unsaved exit handling/shared-editor UI tests remain next increments; full M02 incomplete.
<!-- SECTION:NOTES:END -->

