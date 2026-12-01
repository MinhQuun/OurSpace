---
id: OS-DTP2X1
title: Stage04 - Versioned memory date command
status: done
priority: medium
labels: []
createdAt: '2026-11-27T00:20:01.234Z'
updatedAt: '2026-11-27T00:21:50.971Z'
completedAt: '2026-11-27T00:21:50.971Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Versioned memory date command

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Assign or clear calendar memory date with owner/editor authorization, active Space checks, optimistic version, replay receipt, atomic audit/outbox and assignment provenance.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Assign/clear valid calendar dates with actor/time provenance; reject invalid values.
- [x] #2 Private/shared editor permissions, frozen/revoked/trash rejection and same-version race safety match metadata commands.
- [x] #3 Exact replay emits one audit/outbox; changed replay rejected; database integration, lint/typecheck pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add isolated SQL command using established locking and receipt contract. Exercise date mutation, null clearing, validation, concurrency and full ACL lifecycle in actual PostgreSQL. Provision explicit runtime function grant.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
05a5285b66ed0b2c0cc1be8db18d205fd5fb776c pushed; exact remote SHA verified. lint/typecheck/migrate/provision and PostgreSQL integration PASS13.182s; BuildReport Task04.46. HTTP/UI next.
<!-- SECTION:NOTES:END -->

