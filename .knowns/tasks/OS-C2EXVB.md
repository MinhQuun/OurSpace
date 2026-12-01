---
id: OS-C2EXVB
title: Stage04 — Permission-first uploader filter database foundation
status: done
priority: medium
labels: []
createdAt: '2026-11-28T07:02:38.384Z'
updatedAt: '2026-11-28T07:05:55.205Z'
completedAt: '2026-11-28T07:05:55.205Z'
timeSpent: 0
---
# Stage04 — Permission-first uploader filter database foundation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
D10 filter media by uploader UUID with existing text/tag/type/favorite intersection before pagination; no account lookup or summary disclosure.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Uploader predicate combines with type/text/tag/favorites before keyset limit and current ACL.
- [x] #2 Actual PostgreSQL tests prove private hiding, owner/shared matches, wrong uploader empty and revoke/session hiding.
- [x] #3 Migration/provision/lint/typecheck pass; commit pushed and remote SHA verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add immutable new migration search_media_uploader_page with optional type/uploader; runtime grant; extend sharing lifecycle PostgreSQL assertions; validate and publish foundation before HTTP/UI task.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration/provision/lint/typecheck PASS. PostgreSQL lifecycle42.735s PASS. Commit1a9c5b17284244478dc75f0961999f6199a7bd46 pushed; origin/master exact SHA verified. Uploader HTTP/UI remains next task.
<!-- SECTION:NOTES:END -->

