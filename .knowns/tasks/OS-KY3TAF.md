---
id: OS-KY3TAF
title: Stage04 — Authorize shared album membership editors
status: done
priority: medium
labels: []
createdAt: '2026-11-29T07:15:47.979Z'
updatedAt: '2026-11-29T07:18:13.378Z'
completedAt: '2026-11-29T07:18:13.378Z'
timeSpent: 0
---
# Stage04 — Authorize shared album membership editors

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.86: BRD ML-06 shared album owner/editor membership changes, active Space gate and authorization before retry; private album owner unchanged.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Private owner and active shared owner/editor can add/remove; viewer denied.
- [x] #2 Revoked permissions and frozen Space deny even receipt retries; private media cannot be blindly removed by partner.
- [x] #3 Concurrent owner/editor additions survive; PostgreSQL tests and checks pass, push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
New migration defines locked album edit gate following existing shared-resource lock order, replaces creator-only checks in both commands, adds media type/read checks. Extend actual PostgreSQL lifecycle/concurrency test.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck PASS; actual PG17.961s concurrency/revoke/freeze tests PASS; migration/checksums PASS; HTTP regression13.0s PASS. Pushedcd9f558f626184942f4c8fc67da3ecf1bd674a27; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

