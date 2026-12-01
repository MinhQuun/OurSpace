---
id: OS-4XM8PY
title: Stage04 - ACL-filtered media text and tag search
status: done
priority: medium
labels: []
createdAt: '2026-11-27T13:36:21.978Z'
updatedAt: '2026-11-27T23:24:47.144Z'
completedAt: '2026-11-27T23:24:47.144Z'
timeSpent: 0
assignee: codex
---
# Stage04 - ACL-filtered media text and tag search

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
D10 ML09 foundation: literal case-insensitive text over title/description/tag, exact tag and favorite filters combined AND before pagination; current ACL on every row.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Text matches title/description/tags; tag and favorite conditions combine AND before limit.
- [x] #2 Private, revoked and expired sessions expose no search rows; copies use independent tags.
- [x] #3 Lint/typecheck/migrate/provision and database lifecycle tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
SQL scoped search before keyset limit51; text searches title/description/tags using literal substring, exact tag and personal favorite conditions AND. Extend actual sharing lifecycle for private/source-copy matches, literal wildcards, combined filters, revoke/session denial. API/UI follow separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
fb062c85563ddca092a3ca2708921ede02e723f8 pushed exact remote SHA verified. lint/typecheck/migrate/provision and PG lifecycle PASS35.676s. BuildReport Task04.59. HTTP/UI next; full search filters/sorting still incomplete.
<!-- SECTION:NOTES:END -->

