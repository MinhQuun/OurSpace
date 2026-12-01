---
id: OS-7VTE25
title: Stage04 — Uploader choices HTTP endpoint
status: done
priority: medium
labels: []
createdAt: '2026-11-28T07:13:11.930Z'
updatedAt: '2026-11-28T07:16:07.916Z'
completedAt: '2026-11-28T07:16:07.916Z'
timeSpent: 0
---
# Stage04 — Uploader choices HTTP endpoint

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 GET uploader choices uses existing canonical cookie, origin check, no-store and media request budget.
- [x] #2 Strict optional UUID cursor, bounded50 safe choices and nextCursor; HTTP tests verify own/private/malformed/session boundaries.
- [x] #3 Lint/typecheck/build/HTTP pass; commit/push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Create route from established media-list boundary, add MediaService.uploaders using0119, HTTP assertions in existing fixture; validate and publish.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/build PASS, HTTP2/2 PASS1.1m. Commit1a0187f7028c699cf40f95fdef4f8c4344cfffa1 pushed and origin/master exact SHA verified. Bulk distinct-uploader pagination fixture remains explicit coverage gap; UI next.
<!-- SECTION:NOTES:END -->

