---
id: OS-5YCCNQ
title: Stage04 — Gallery upload date and timezone controls
status: done
priority: medium
labels: []
createdAt: '2026-11-28T16:44:38.054Z'
updatedAt: '2026-11-28T16:49:39.121Z'
completedAt: '2026-11-28T16:49:39.121Z'
timeSpent: 0
---
# Stage04 — Gallery upload date and timezone controls

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Explicit upload day bounds and timezone apply with other filters; reversed range validation and per-bound/all clearing.
- [x] #2 Desktop/mobile actual tests verify timezone changes day result and clearing restores gallery.
- [x] #3 Lint/typecheck/build/browser pass; commit pushed.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add draft/applied uploaded bounds/zone using existing timezone options; send timezone only when bounded; real browser fixture near UTC midnight checks zone switching and resets.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/build PASS; actual desktop/mobile4/4 PASS2.9m. Commit30cee5fdb4865f4cdb4d56ec20c773e485773488 pushed and remote SHA verified. App timezone default used; account preference integration remains explicit follow-up.
<!-- SECTION:NOTES:END -->

