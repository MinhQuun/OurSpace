---
id: OS-KJT2Y4
title: Stage04 - Durable Keep Separate upload decision
status: done
priority: medium
labels: []
createdAt: '2026-11-26T10:14:01.523Z'
updatedAt: '2026-11-26T10:15:51.535Z'
completedAt: '2026-11-26T10:15:51.535Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Durable Keep Separate upload decision

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Explicit owner confirmation records immutable separate intent idempotently; reuse conflicts while cancellation remains possible.
- [x] #2 DB tests prove separate creates distinct private media once and rejects foreign, unconfirmed, cancelled and conflicting decisions.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Separate decision table bound to intent; account/session/item lock order; independent receipt/audit; block reuse when decision exists. HTTP/UI follow next.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
PostgreSQL Separate/reuse2/2 PASS15.633s; lint/typecheck PASS. Commit8d65cf1838271baa54496e39e66dcf3132feae29 pushed; remote master verified. Next API/status and duplicate-choice UI; generic upload not yet gated.
<!-- SECTION:NOTES:END -->

