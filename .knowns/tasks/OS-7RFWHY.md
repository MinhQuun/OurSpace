---
id: OS-7RFWHY
title: Stage04 — Repair repeat album membership commands
status: done
priority: medium
labels: []
createdAt: '2026-11-29T01:20:30.048Z'
updatedAt: '2026-11-29T01:23:02.621Z'
completedAt: '2026-11-29T01:23:02.621Z'
timeSpent: 0
---
# Stage04 — Repair repeat album membership commands

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.79: correct inherited constant outbox revision collision when adding/removing media repeatedly; retain current authorization and retry semantics.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Repeat add/remove and membership in another album succeed without outbox uniqueness collision.
- [x] #2 Command retries do not repeat mutation/audit/outbox; permission denial remains enforced.
- [x] #3 Lint/typecheck and PostgreSQL regression pass; isolated commit pushed and verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Serialize commands on album row before receipt lookup; advance album version and use album identity/version for membership outbox events. Add new migration, replace direct fixture restoration with real commands and verify retry/event counts.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration0124 and real commands replace direct fixture restoration. PostgreSQL PASS13.602s includes repeat add/remove, multi-album, exact sequential and concurrent retry event/version assertions, ACL. Lint/typecheck and local migration checksum PASS.

Pushed 1a545a541ff76afc9276a1eeb0f39cadadf5f1a5; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

