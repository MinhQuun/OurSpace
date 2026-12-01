---
id: OS-2ZKE4R
title: Stage04 - Viewer memory date editor
status: done
priority: medium
labels: []
createdAt: '2026-11-27T00:25:22.667Z'
updatedAt: '2026-11-27T00:29:40.647Z'
completedAt: '2026-11-27T00:29:40.647Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Viewer memory date editor

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Date-only editing/clearing with existing draft, replay, conflict and authorization behavior; explicit metadata/date edit mode prevents one save discarding another draft.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner/editor can assign and clear date; unknown is explicit.
- [x] #2 Dirty/pending date uses existing exit/visibility/retry protection and switching mode cannot discard it.
- [x] #3 Lint/typecheck/build and desktop/mobile real backend tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add date mode to existing editor, retaining single draft/pending command and version conflict handling. Display raw calendar date without Date conversion. Browser tests assign/clear on desktop/mobile; existing metadata/shared guards regress.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
4dbc7c07a2199061bbca15f1962a4ae61604dd4f pushed exact remote SHA verified. lint/typecheck/build PASS; owner desktop/mobile2/2 PASS44.4s; shared2/2 same build PASS. Date-specific retry/conflict browser tests not separately run; shared implementation and date DB/HTTP checks documented. BuildReport Task04.48.
<!-- SECTION:NOTES:END -->

