---
id: OS-JGJEP6
title: Stage07.02 — M03 Place detail, search, edit and sharing
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:25:12.481Z'
updatedAt: '2026-12-24T09:39:02.450Z'
completedAt: '2026-12-24T09:39:02.450Z'
timeSpent: 0
assignee: codex
---
# Stage07.02 — M03 Place detail, search, edit and sharing

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-02 · AC-M03-10–11,14,56,66–68,76. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Stable detail link, tags, scoped search, archive and role-specific actions.
- [x] #2 Owner, editor, viewer and denial including live revoke, concurrent field edits and retained draft. Test API, database and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Place detail, search, edit and sharing, exercise AC-M03-10–11,14,56,66–68,76, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage 07.02 on 9abb61e6cc8bd9512d7d03742f34868ebca463f1 + directory changes. AC1 private direct URL, tags, name and archive, filtered Back, live permissions. AC2 viewer/editor/owner, stale writes, reconcile draft, revoke, freeze and consent bound to space+recipient. PostgreSQL M03+M05 4/4 and Playwright M03 8/8. Reviewer directory_review accepted REV-0057–0059. Linked cover and Visit filters remain separate tasks.
<!-- SECTION:NOTES:END -->

