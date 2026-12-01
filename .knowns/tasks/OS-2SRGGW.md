---
id: OS-2SRGGW
title: Stage04 — Owner source version for album decisions
status: done
priority: medium
labels: []
createdAt: '2026-11-29T12:31:33.826Z'
updatedAt: '2026-11-29T23:49:58.364Z'
completedAt: '2026-11-29T23:49:58.364Z'
timeSpent: 0
---
# Stage04 — Owner source version for album decisions

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.91: expose current resource sharing version only to media owner, distinct from metadata version, for explicit album sharing UI.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner gets exact resource sharingVersion; partner receives null despite read/edit grant.
- [x] #2 Sharing updates sharingVersion independently of metadata version; commands consume returned version.
- [x] #3 Migration/provision/lint/typecheck/build/HTTP pass and push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
SQL owner-only scalar function with live ACL; expose nullable detail property and type. Real HTTP uses returned version, checks partner null and independent increment after share.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Resume confirmed actual HEAD/worktree. HTTP16.9s PASS owner context/partner null/independent version increment. Prior migration/provision/lint/typecheck/build PASS. Preparing isolated commit.

Pusheda7c00b27a1692b1a416fcd90e4dff48785dc07b9; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

