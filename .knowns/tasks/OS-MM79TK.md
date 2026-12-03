---
id: OS-MM79TK
title: Stage05.1 — M01 private Photobook domain and API
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - privacy
createdAt: '2026-12-03T04:47:52.365Z'
updatedAt: '2026-12-03T04:51:20.877Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 AC-01
  - M01 AC-02
  - M01 AC-03
  - M01 AC-04
  - M01 AC-05
  - M01 AC-41
  - M01 AC-68
---
# Stage05.1 — M01 private Photobook domain and API

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the first M01 server-side vertical slice: create and list private Photobooks and atomically create a stable-ID opening Page. Additive PostgreSQL schema, actor-scoped SECURITY DEFINER functions, validation, idempotency, authenticated HTTP endpoints, and actual DB/API tests. Desktop/mobile UI is a separate dependent task.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Create accepts portrait/landscape and valid non-empty title; duplicate titles receive independent stable IDs.
- [ ] #2 Database derives owner from the live session and defaults the M10 resource to Private; client cannot supply owner or visibility.
- [ ] #3 Creation transaction creates exactly one stable-ID opening Page; same command retry is idempotent and mismatched reuse is rejected.
- [ ] #4 Book listing/detail returns only current actor-authorized books/pages; private content is not discoverable to another account.
- [ ] #5 Fresh randomized PostgreSQL integration and authenticated HTTP allow/deny, validation, idempotency tests pass; no mock is used as acceptance evidence.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect current M10 session/resource ACL, migration, provisioning and API handler conventions. 2. Add migration for M01 Book/Page and actor-scoped create/list/detail functions; no direct runtime table grants. 3. Add typed server-only service with strict input validation and existing authenticated handler conventions. 4. Add route wiring to local runtime. 5. Add unit/HTTP and randomized live PostgreSQL integration tests for owner/private/other actor, retries, valid/invalid input and initial page. 6. Run related checks, review scoped diff/secrets, commit/push source task, verify remote SHA, update Build Report, reread full current Findings and continue dependent UI task.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Started after rereading the full current Docs/04_OURSPACE_REVIEW_FINDINGS.md. This is the first ordered M01 slice after M02 implementation checkpoints; M02 findings remain stale/pending reviewer reconciliation and no finding status is changed here.

Task narrowed to the server-side Book/Page domain and authenticated API slice so the responsive UI ships as a separate focused task OS-RSDNDV.
<!-- SECTION:NOTES:END -->

