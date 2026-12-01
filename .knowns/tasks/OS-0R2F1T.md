---
id: OS-0R2F1T
title: Stage04 - Viewer browser Back lifecycle
status: done
priority: medium
labels: []
createdAt: '2026-11-26T15:15:25.017Z'
updatedAt: '2026-11-26T15:19:26.162Z'
completedAt: '2026-11-26T15:19:26.162Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Viewer browser Back lifecycle

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Browser Back closes active viewer while preserving gallery; close/Escape consume modal history entry; denial/unmount cleans current entry. Actual desktop/mobile browser history verification.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Browser Back closes viewer without leaving /media or losing loaded gallery.
- [x] #2 Close/Escape clean modal history and restore focus; denied/unmount do not leave active modal entry.
- [x] #3 Lint/typecheck/build and real desktop/mobile browser tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Push only an opaque marker, preserve Next history state; popstate closes modal; explicit dismiss consumes own entry. Stable gallery close callback; test Back and close with real previews.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
c57f646896ae44b24828875c696b6c120efa9f74 pushed; remote SHA verified equal. Lint/typecheck/build PASS; actual desktop/mobile2/2PASS34.1s Back/close/Escape/denial. Forward restore not implemented; no private context stored in history. Next metadata/detail permission flow.
<!-- SECTION:NOTES:END -->

