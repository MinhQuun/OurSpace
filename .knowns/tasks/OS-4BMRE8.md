---
id: OS-4BMRE8
title: Stage04 - Authorized large image rendition for viewer
status: done
priority: medium
labels: []
createdAt: '2026-11-26T15:07:24.751Z'
updatedAt: '2026-11-26T15:10:33.748Z'
completedAt: '2026-11-26T15:10:33.748Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Authorized large image rendition for viewer

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Separate bounded viewer rendition from thumbnails; same live ACL and metadata stripping, shared request budget, explicit independent size configuration. No original download exposure.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Viewer endpoint produces separately bounded metadata-free WebP with same live authorization and shared preview budget.
- [x] #2 Real HTTP verifies viewer dimensions independent of thumbnail and foreign/revoked sessions denied.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Reuse preview security/processing with explicit viewer edge setting; path /api/media/view/[mediaId]. Test actual image bytes; document separate preview/original semantics.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0844938345957e87fe443755bc8b4204cda11287 pushed; remote master SHA equal. Lint/typecheck/build/31unit PASS; real HTTP1/1PASS14.8s includes independent dimensions, no EXIF/ICC, foreign/unauthenticated/revoked denials. Next viewer UI.
<!-- SECTION:NOTES:END -->

