---
id: OS-1TSXNB
title: Stage04 - ACL-scoped media detail metadata reader
status: done
priority: medium
labels: []
createdAt: '2026-11-26T15:20:24.438Z'
updatedAt: '2026-11-26T15:22:19.925Z'
completedAt: '2026-11-26T15:22:19.925Z'
timeSpent: 0
assignee: codex
---
# Stage04 - ACL-scoped media detail metadata reader

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Database reader returns safe current media description/title/timestamps/version/original byte size by logical media ID. Shared-copy metadata/ACL independent of source; deny private/trash/revoked. No storage binding or GPS/profile leakage.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Safe media detail fields only; current ACL gates every logical ID including shared copies.
- [x] #2 Integration proves private/missing equivalence, copy metadata independence, source trash survival, revoked grants/sessions deny.
- [x] #3 Migration/runtime provision, lint/typecheck and relevant DB test pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Migration0106 read-only SECURITY DEFINER fixed search_path, explicit runtime grant; extend actual sharing lifecycle DB integration with field allowlist and copy isolation.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
6b2e643469b7be3fbb463801d0502cab53fb0e9e pushed; remote SHA equal. Lint/typecheck/migration/provision PASS. Actual PG sharing lifecycle1/1PASS24.483s verifies safe fields, copy metadata independence/source trash survival/revoked denial. API/UI and metadata edits/dates/tags pending.
<!-- SECTION:NOTES:END -->

