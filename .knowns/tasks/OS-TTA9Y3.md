---
id: OS-TTA9Y3
title: Stage04 - Versioned media title description command
status: done
priority: medium
labels: []
createdAt: '2026-11-26T15:28:59.019Z'
updatedAt: '2026-11-26T15:31:24.672Z'
completedAt: '2026-11-26T15:31:24.672Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Versioned media title description command

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Atomic authorized update of logical media title/description for owner/private and active-space owner/editor; version conflict, idempotency, audit/outbox, immutable original bytes.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner/private and active-space owner/editor may change only title/description; viewer/foreign/frozen/trashed/revoked denied.
- [x] #2 Expected media version and idempotent command receipts prevent lost updates and duplicate side effects; audit/outbox atomic; original remains unchanged.
- [x] #3 Actual PostgreSQL tests cover retries/conflicts/concurrency and lifecycle denials; lint/typecheck/migration/provision pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Migration0107 uses existing shared edit guard or locked private-owner path, locks media/version, checks receipt after current authorization, updates metadata and resource revision, emits audit/outbox. Explicit runtime grant; standalone DB integration scenarios.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
ddf8343d6d40032def270d2c3474a5e76ac84aae pushed, remote SHA verified equal. Lint/typecheck/migrate/provision PASS; PG1/1PASS11.188s validates owner/editor permissions, retry exactly-once, stale/race, revoked/frozen/trash/session denial, original binding unchanged. HTTP/UI pending.
<!-- SECTION:NOTES:END -->

