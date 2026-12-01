---
id: OS-0ZPZ52
title: Stage04 — Permission-filtered uploader choices foundation
status: done
priority: medium
labels: []
createdAt: '2026-11-28T07:10:09.402Z'
updatedAt: '2026-11-28T07:12:51.377Z'
completedAt: '2026-11-28T07:12:51.377Z'
timeSpent: 0
---
# Stage04 — Permission-filtered uploader choices foundation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Bounded uploader choices from readable media only; own flag and names only under existing profile-field grants; no private account discovery.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Bounded keyset uploader choices derive only from current readable media.
- [x] #2 Display name only own or explicitly shared profile-field permission; grant/session revocation removes visibility.
- [x] #3 Actual PostgreSQL tests, lint/typecheck and migration pass; commit pushed.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Create uploader option function returning UUID/self/displayName, limit51 by UUID. Reuse read_partner_profile for explicit name grants, avoid duplicating authorization logic. Extend actual sharing lifecycle tests with private/shared/revocation assertions.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration/provision/lint/typecheck PASS. PostgreSQL46.994s PASS profile name grant/revoke plus object/session ACL and keyset boundary. Commitb7ec05953b20b47846250ed0eb350a75bf9d3c20 pushed, remote SHA verified.
<!-- SECTION:NOTES:END -->

