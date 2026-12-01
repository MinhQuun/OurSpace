---
id: OS-5MGSZ4
title: Stage04 - Media tag viewer editor
status: done
priority: medium
labels: []
createdAt: '2026-11-27T13:32:18.242Z'
updatedAt: '2026-11-27T13:35:35.987Z'
completedAt: '2026-11-27T13:35:35.987Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Media tag viewer editor

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Display authorized tags as text; edit independent tag rows, validate blank/duplicate and preserve existing versioned draft/retry flow on desktop/mobile.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authorized viewer displays tag text; owner/editor can add/remove via versioned form.
- [x] #2 Blank/duplicate validation and existing draft/retry/conflict protections remain.
- [x] #3 Lint/typecheck/build and desktop/mobile backend tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add tag mode to existing single-draft metadata editor with separate rows, trim/duplicate validation and empty clear. Render text-only tags. Exercise owner add/blank rejection/clear on desktop/mobile and shared regression tests.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
839748d8b07a202d62215f014fb06889b0ec4510 pushed exact remote verified. lint/typecheck/build + desktop/mobile4/4 PASS1.4m; BuildReport Task04.58. Tag search next.
<!-- SECTION:NOTES:END -->

