---
id: OS-T0VBQP
title: Stage04 — Apply tag changes to selected Gallery media
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - bulk-actions
  - tags
createdAt: '2026-12-01T13:39:37.609Z'
updatedAt: '2026-12-01T13:44:00.064Z'
completedAt: '2026-12-01T13:44:00.064Z'
timeSpent: 0
fulfills:
  - P0-M02-02
  - BRD M02 ML-02
  - BR-M02-032
  - BR-M02-033
  - AC-M02-47
  - AC-M02-60
  - AC-M02-61
---
# Stage04 — Apply tag changes to selected Gallery media

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Extend Gallery multi-selection with real per-media tag add/remove operations. Preserve all tags not targeted by the operation; read current versions and edit context from the authorized media detail API, submit the existing versioned tag command per item, report partial results, and retry only failed media with stable command IDs after ambiguous network errors. Cover desktop/mobile with PostgreSQL-backed tests, permission denial, partial failure and retry; run lint/typecheck/build and report/commit/push.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Selected ACL-filtered loaded media support exact add/remove of one trimmed tag while preserving every other existing tag.
- [ ] #2 Each media detail is fetched under the current session to obtain editable context and version; server applies the existing versioned tag write and rechecks authorization.
- [ ] #3 Partial failures retain only failed media; retries reuse original command IDs after uncertain transport results, while version conflicts use a refreshed version on the next user attempt.
- [ ] #4 PostgreSQL-backed desktop/mobile tests verify partial failure, exact retry, tag preservation, removal, and durable tags; lint/typecheck/production build pass.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented and pushed in 4d170ce68a50e12a8fc3ba41a9a6515a7484c9ca; Build Report checkpoint f76ad5c5fd75a3ef8bc1b1c2e67b5586da1878c0 pushed and exact origin/master SHA verified. Lint/typecheck/build PASS. PostgreSQL-backed desktop/mobile E2E 2/2 PASS verifies per-item tag preservation, partial failure and exact-command retry, then remove behavior. Gallery tag updates use existing versioned authorization contract.
<!-- SECTION:NOTES:END -->

