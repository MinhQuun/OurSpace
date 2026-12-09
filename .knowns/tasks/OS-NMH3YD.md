---
id: OS-NMH3YD
title: Stage05.64a — list publication milestones for the Photobook owner
status: in-review
priority: medium
labels:
  - stage05
  - m01
  - p0
createdAt: '2026-12-09T09:45:18.682Z'
updatedAt: '2026-12-09T09:47:15.790Z'
timeSpent: 104
---
# Stage05.64a — list publication milestones for the Photobook owner

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB-11 and §8.9 require accessible version milestones. Deliver the database read boundary for immutable publish milestones first.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An active owner can page through existing publication milestones without touching draft or snapshot state.
- [x] #2 Another account, revoked session and trashed book return no rows. Runtime receives only explicit function access.
- [x] #3 Fresh PostgreSQL regression and project gates pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add an additive database migration, provision the runtime grant, and test with a fresh database. Return only milestone metadata in newest-first cursor order. Preview, restore and browser UI follow separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Fresh PostgreSQL integration passed with 27 real publications, bounded descending pagination, unrelated account, invalid/revoked sessions and deleted resource. Verified absence of PUBLIC execute permission. Lint, typecheck and requirements (18) passed. Only the publication metadata SQL boundary is implemented.
<!-- SECTION:NOTES:END -->

