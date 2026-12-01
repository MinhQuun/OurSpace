---
id: OS-5WY20Q
title: Stage04 - Versioned media tag editing
status: done
priority: medium
labels: []
createdAt: '2026-11-27T13:25:24.716Z'
updatedAt: '2026-11-27T13:28:26.749Z'
completedAt: '2026-11-27T13:28:26.749Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Versioned media tag editing

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Owner/editor tag replacement with optimistic media version, current shared Space authorization, exact replay and atomic audit; reuse tag identities in media owner's scope.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner/editor can replace or clear tags; invalid arrays rejected, identities reused without changing originals.
- [x] #2 Version conflicts, replay and active/shared authorization enforced atomically.
- [x] #3 Lint/typecheck/migrate/provision and database integration pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Reuse established metadata command lock/receipt contract. Validate one-dimensional distinct trimmed tag values; replace memberships atomically, reuse owner-scoped identities, increment media/resource revisions and emit audit/outbox. Extend actual DB tests for clear/replay/concurrency and shared ACL lifecycle.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
c55474d18585225ad56473a6a7142c5168b01f61 pushed exact remote verified. lint/typecheck PASS; recovered stopped Docker/PG, migration/provision and PG tag integration PASS13.644s. BuildReport Task04.56. Tag API/UI/search next.
<!-- SECTION:NOTES:END -->

