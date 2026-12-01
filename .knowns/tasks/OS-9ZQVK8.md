---
id: OS-9ZQVK8
title: Stage04 — Album detail read context
status: done
priority: medium
labels: []
createdAt: '2026-11-30T00:15:28.875Z'
updatedAt: '2026-11-30T06:39:46.472Z'
completedAt: '2026-11-30T06:39:46.472Z'
timeSpent: 0
---
# Stage04 — Album detail read context

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.96: ACL filtered album title/description/current version and editability for metadata UI. No inaccessible membership counts.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Readable album returns exact metadata, string version and advisory editability; foreign/missing404.
- [x] #2 Viewer cannot edit, editor can, revoked loses detail and disconnecting cannot edit.
- [x] #3 Strict detail query rejects ambiguous fields; runtime HTTP checks pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
SQL0134 read_album_detail with can_read_resource and same advisory gate as0128; GET album?id strict query and minimal DTO. HTTP owner/viewer/editor/revoked/frozen tests; validate/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration/provision/lint/typecheck/build PASS; HTTP PASS13.4s. Corrected test expectation: disconnecting without space_disconnects.processing_until means partner404 per SQL0042; owner can_edit=false. Preparing commit.

PUSHED 12df3008036e261eeb0252e0d89af0a93e778c7d; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

