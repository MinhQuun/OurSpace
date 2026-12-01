---
id: OS-MS4HKY
title: Stage04 — Album library query with scopes search and sorting
status: done
priority: medium
labels: []
createdAt: '2026-12-01T00:10:01.738Z'
updatedAt: '2026-12-01T00:12:07.424Z'
completedAt: '2026-12-01T00:12:07.424Z'
timeSpent: 0
---
# Stage04 — Album library query with scopes search and sorting

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.108 DB slice for BRD M02 ML-05: authorized All/My/Shared albums, literal title search, name/created/updated keyset ordering and safe cover reference.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authorized all/mine/shared filters and literal case-insensitive title search.
- [x] #2 Stable 51-row keyset name ascending/date descending order and ACL-filtered cover.
- [x] #3 Real PostgreSQL tests validate private isolation, scopes, sorting, cursor and invalid parameters.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Introduce read-only security-definer SQL function with strict filter validation and opaque key/id pagination; return card metadata and authorized cover. Validate using real PostgreSQL then lint/typecheck, scan/commit/push. HTTP/UI follow in subsequent tasks.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
27841df1a48a4d20f2d73a16517a8bc0718c1a48 pushed, exact remote SHA verified. PostgreSQL query test PASS9.747s incl63-row paging, scopes/search/revocation; lint/typecheck/migration and secret checks pass. HTTP/runtime/UI next; full M02 incomplete.
<!-- SECTION:NOTES:END -->

