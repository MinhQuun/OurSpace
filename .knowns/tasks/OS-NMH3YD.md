---
id: OS-NMH3YD
title: Stage05.64a — list publication milestones for the Photobook owner
status: done
priority: medium
labels:
  - stage05
  - m01
  - p0
createdAt: '2026-12-09T09:45:18.682Z'
updatedAt: '2026-12-11T06:48:38.870Z'
completedAt: '2026-12-11T06:48:38.870Z'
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

Individual acceptance on the 0255 schema. AC1: migration 0244 (0bae6e8c) defines a STABLE SELECT projecting just four metadata columns; the fresh test checked versions 27..3 then 2..1 using the exclusive cursor. AC2: inspected the owner, active-resource, non-trashed and read-permission filters and explicit runtime grant. The same test checked empty results for other/invalid/revoked sessions and a deleted resource, and no PUBLIC execute privilege. AC3: test_m01_owner_publication_milestones is recorded ok in stage05-0255-db.log, the PB-11 HTTP run uses the provisioned runtime role, and local lint, typecheck, requirements and build passed.
<!-- SECTION:NOTES:END -->

