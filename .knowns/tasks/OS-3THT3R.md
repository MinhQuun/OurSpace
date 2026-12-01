---
id: OS-3THT3R
title: Stage04 — Verify album purge UI retry
status: done
priority: medium
labels: []
createdAt: '2026-12-01T00:00:22.056Z'
updatedAt: '2026-12-01T00:03:38.523Z'
completedAt: '2026-12-01T00:03:38.523Z'
timeSpent: 0
---
# Stage04 — Verify album purge UI retry

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.106: exercise accepted album purge through Trash Center, lose actual successful response, retry identical command, assert source album removed but original media retained.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Confirmed purge completes against real server and retry sends identical command with one audit.
- [x] #2 Purged album and memberships disappear while original media remains readable on desktop/mobile.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Extend existing uploaded-PNG album lifecycle after restore: trash again, accept purge, abort successful response, retry and assert database/source gallery invariants. Lint/typecheck and desktop/mobile E2E; scan/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Commit7a8c9b5a16085ca8aa27993b2a268bab166fb450 pushed, remote exact SHA verified. Lint/typecheck and actual desktop/mobile purge E2E2/2 PASS1.4m; one audit, album/membership deleted, original still visible. Secret/diff clean.
<!-- SECTION:NOTES:END -->

