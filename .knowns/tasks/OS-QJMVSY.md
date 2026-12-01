---
id: OS-QJMVSY
title: Stage04 — Manage media album membership in viewer
status: done
priority: medium
labels: []
createdAt: '2026-11-29T12:18:19.949Z'
updatedAt: '2026-11-29T12:22:50.493Z'
completedAt: '2026-11-29T12:22:50.493Z'
timeSpent: 0
---
# Stage04 — Manage media album membership in viewer

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.88: paged editable album selector and add/remove controls, explicit keep-current-rights confirmation, pending-command retry integrated with viewer draft guard. Shared copy/share alternatives remain separately pending.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Viewer lists editable paged album destinations and adds/removes selected media without changing its rights.
- [x] #2 Explicit confirmation, pending exact retry, and viewer leave guard prevent accidental duplicate/uncertain actions.
- [x] #3 Desktop/mobile real membership/noncascade/retry tests and required checks pass; push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add AlbumMembership control with revalidated destinations and immutable pending command; integrate third dirty source into viewer. Test real uploaded media add/remove/retry and gallery filtered refresh. Share-existing/copy alternatives remain separate incomplete P0.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/build PASS. Desktop/mobile actual membership retry/noncascade/leave-guard plus shared regression4/4 PASS1.7m. Keep-current-rights path only; Share Existing/Shared Copy/bulk remain incomplete P0, explicitly reported.

Pushed076fa232b69caa381d5fbe3f6afd0109eaa76b00; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

