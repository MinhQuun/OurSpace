---
id: OS-NA47SN
title: Stage04 - Bounded metadata PATCH HTTP
status: done
priority: medium
labels: []
createdAt: '2026-11-26T15:32:19.419Z'
updatedAt: '2026-11-26T15:34:31.605Z'
completedAt: '2026-11-26T15:34:31.605Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Bounded metadata PATCH HTTP

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Strict PATCH title/description with commandId, exact version and nullable spaceId; live session and Origin; bounded UTF8 JSON; shared media mutation budget; real retry/conflict/denial tests.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 PATCH strict fields/canonical version/nullable Space, 16KiB streaming UTF8 JSON, mandatory Origin and shared write budget.
- [x] #2 Actual HTTP retry returns same result once, stale version409, invalid400, oversized413, foreign403, no origin/session denied.
- [x] #3 Lint/typecheck/build and actual HTTP pass; no original bytes changed.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Service validates exact command shape and bigint string. Same detail route GET/PATCH, writes share media_share policy. PostgreSQL command remains authorization/concurrency authority; verify response and stored metadata via HTTP.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
f4b2fd0fb97f0d7734cc4f433185157a80b192af pushed; remote exact SHA verified. Lint/typecheck/build PASS; real Next HTTP1/1PASS22s mutation/retry/version conflict/shape/size/origin/session/foreign denial plus existing original decoding. Writes share media_share20/min. Next edit context/UI.
<!-- SECTION:NOTES:END -->

