---
id: OS-A73EPK
title: Stage04 - Account-scoped media favorites storage
status: done
priority: medium
labels: []
createdAt: '2026-11-27T00:30:21.205Z'
updatedAt: '2026-11-27T00:32:27.533Z'
completedAt: '2026-11-27T00:32:27.533Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Account-scoped media favorites storage

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement M02 D11 BR-M02-012 AC39/40: User x Media favorite state, private read projection filtered by current media ACL; no sharing or copy inheritance.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Favorite state belongs to User x Media and never changes media ACL or another account state.
- [x] #2 Read returns only current session account state for currently readable media; revoked/session/trashed resources hidden.
- [x] #3 Migration/provision/lint/typecheck and database lifecycle tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add RLS-protected account/media state with stable version including unfavorite tombstone. Expose only caller favorite for readable live media. Extend actual sharing lifecycle test to verify no cross-account or copy inheritance and revocation hiding. Mutation/API/UI next.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
58c9d2f4e962b9b1085945190f1b210efb194171 pushed exact remote verified. lint/typecheck/migrate/provision and PG lifecycle PASS28.116s. BuildReport Task04.49. Storage/read only; versioned mutation then HTTP/UI/filter next.
<!-- SECTION:NOTES:END -->

