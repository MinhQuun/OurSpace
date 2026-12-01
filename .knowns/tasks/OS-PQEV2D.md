---
id: OS-PQEV2D
title: Stage04 - Viewer current metadata information panel
status: done
priority: medium
labels: []
createdAt: '2026-11-26T15:25:29.486Z'
updatedAt: '2026-11-26T15:28:10.503Z'
completedAt: '2026-11-26T15:28:10.503Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Viewer current metadata information panel

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Read current media detail before showing viewer; render description and upload/update dates from server, preserve preview/original distinction. No stale gallery metadata fallback on failed detail request.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Viewer shows current server description/title/timestamps only after metadata and image authorization succeed.
- [x] #2 Detail network failure renders error without stale image/title; denial clears private data.
- [x] #3 Actual desktop/mobile tests verify updated metadata and failure behavior, with lint/typecheck/build passing.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Fetch detail before rendition and bind safe fields after both succeed. Render description as plain React text. Test DB metadata change after gallery load and network failure without fallback.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
30a0e5787c97625c0c23893ba7130dca4b170a59 pushed; remote master SHA equal. Lint/typecheck/build PASS; actual desktop/mobile2/2PASS36s updated metadata after gallery load, plain text rendering, detail network error no staleimage/title, revoked session regression. Next versioned metadata update.
<!-- SECTION:NOTES:END -->

