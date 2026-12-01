---
id: OS-SQR69G
title: Stage04 - Authenticated media detail HTTP
status: done
priority: medium
labels: []
createdAt: '2026-11-26T15:22:47.350Z'
updatedAt: '2026-11-26T15:25:26.439Z'
completedAt: '2026-11-26T15:24:59.174Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Authenticated media detail HTTP

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
GET /api/media/detail/[mediaId] exposes safe ACL-gated metadata with no-store, live session/origin validation and shared media-list budget; actual HTTP tests.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 GET returns explicit safe metadata with ISO dates and exact version string; no private storage or profile fields.
- [x] #2 Invalid query/ID/cookie/origin denied; foreign/missing indistinguishable and revoked session denied.
- [x] #3 Lint/typecheck/build and real Next/PG HTTP tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
MediaService.detail wraps read_media_detail; strict path route shares media_list budget120/min, no-store. Test safe response and denial boundaries with actual uploaded image.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/build PASS; real Next/PG/Storage HTTP1/1 PASS18.2s including exact metadata and denial cases. Commit/push evidence recorded in following checkpoint.

Commit8e4fa2dfd06ceff06409322d39b947eb97b2b7ab pushed and remote SHA verified equal.
<!-- SECTION:NOTES:END -->

