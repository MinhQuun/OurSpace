---
id: OS-MDWKTT
title: Stage04 — Filter gallery by photo or video
status: done
priority: medium
labels: []
createdAt: '2026-11-28T06:49:31.162Z'
updatedAt: '2026-11-28T07:01:52.413Z'
completedAt: '2026-11-28T07:01:52.413Z'
timeSpent: 0
---
# Stage04 — Filter gallery by photo or video

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
D10 media type filter combined with q/tag/favorites, ACL before pagination, scoped cursor and desktop/mobile control.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Photo/video filter applies with ACL and existing filters before keyset limit.
- [x] #2 API rejects invalid/repeated type and cursor scope changes; pagination and foreign access tested.
- [x] #3 Gallery type selector and clear-all work on desktop/mobile; validations pass and commit pushed.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add new SQL search function preserving applied migrations, strict optional type API and scope, gallery selector; validate HTTP pagination/private hiding and browser selection.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration/provision/lint/typecheck/build PASS; final HTTP/desktop/mobile6/6 PASS3.5m. Fixed accessible name; HTTP upload scenario completes36.4s, adjusted full scenario timeout120s. Synthetic video metadata tests filter only, ingestion/playback remain incomplete.

Commit39956f28e73696068427692b5f01092dc5e0345c pushed and origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

