---
id: OS-35FV8J
title: Stage04 — Uploader choice network retry preserves filter
status: done
priority: medium
labels: []
createdAt: '2026-11-28T16:18:01.580Z'
updatedAt: '2026-11-28T16:20:28.747Z'
completedAt: '2026-11-28T16:20:28.747Z'
timeSpent: 0
---
# Stage04 — Uploader choice network retry preserves filter

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Failed choices refresh removes stale labels but keeps selected uploader UUID.
- [x] #2 Retry restores real choice and gallery remains filtered on desktop/mobile.
- [x] #3 Lint/typecheck and browser tests pass; commit pushed.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inject network failure only for uploader choices, assert preserved selection and unavailable label; remove fault and refresh real endpoint; retain existing full gallery flow.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck PASS; actual desktop/mobile2/2 PASS1.6m. Commit12d53ca34b3aa9eed3011c28d043bedf25a2faae pushed and remote SHA verified.
<!-- SECTION:NOTES:END -->

