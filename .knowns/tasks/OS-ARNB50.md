---
id: OS-ARNB50
title: Stage04 — Bound album selector requests with pagination
status: done
priority: medium
labels: []
createdAt: '2026-11-29T07:03:18.868Z'
updatedAt: '2026-11-29T07:07:06.050Z'
completedAt: '2026-11-29T07:07:06.050Z'
timeSpent: 0
---
# Stage04 — Bound album selector requests with pagination

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.82: current-ACL album choices 50 per page, minimal id/title projection, validated UUID cursor, load more UI.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Album choices return at most50 id/title rows with UUID cursor and current ACL before limit.
- [x] #2 UI appends/deduplicates pages; refresh/visibility/failure clear cursor and stale labels.
- [x] #3 HTTP52 albums prove50+2 and validation/private denial; UI and required checks pass, push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add SQL0125 minimal choices with UUID keyset. Add AlbumService.choices and strict GET query, retain old list for compatibility. Wire selector pagination, verify HTTP52 fixture and desktop/mobile.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration/provision/lint/typecheck/build PASS. Actual HTTP + desktop/mobile52-album tests3/3 PASS20.8s. Pushed65e046ffa6c2d6801128e463a4611fdb3e3de305; remote exact SHA verified.
<!-- SECTION:NOTES:END -->

