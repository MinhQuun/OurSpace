---
id: OS-D5CQVZ
title: Stage05 — Fix Photobook Page 2 collaboration authorization regression
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - collaboration
  - regression
createdAt: '2026-12-07T06:54:38.666Z'
updatedAt: '2026-12-07T07:07:05.489Z'
completedAt: '2026-12-07T07:07:05.489Z'
timeSpent: 737
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage05 — Fix Photobook Page 2 collaboration authorization regression

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Reproduce and root-cause the Photobook E2E failure where the owner creates Page 2 but its authenticated collaboration editor is rejected. Fix the underlying authorization/session/page-selection defect without weakening M01/M10 ACLs, then verify desktop and mobile E2E against isolated synthetic PostgreSQL.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The current failure is reproduced or conclusively disproved against a fresh isolated PostgreSQL database, and the precise denied condition is identified.
- [x] #2 An Owner can create/select/edit a second Draft Page and the canonical database row persists the edit; another account still cannot read or edit private Draft content.
- [x] #3 Relevant desktop/mobile browser coverage and lint/typecheck pass; Build Report records evidence and any remaining limits.
- [x] #4 Focused code and documentation commits are pushed to origin/master and their remote SHA is verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Check current migrations/runtime and reproduce the exact desktop/mobile E2E failure in an isolated synthetic database. 2. Inspect ticket issuance, page projection, and authorization predicates to identify which fact causes denial. 3. Add a focused regression at the failing boundary and make the smallest ACL-preserving correction. 4. Run targeted E2E on desktop/mobile plus lint/typecheck and relevant database tests; run build if production bundle changes. 5. Review diff/secret scan, commit and push code, update Build Report in a separate commit, verify remote SHA, then close task only if every AC is evidenced.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Reproduced on 2026-12-07 against isolated `ourspace_codex0520` with fresh synthetic test accounts/book/pages on both desktop and mobile. The E2E snapshot exposed two Simple Editors after Page 2 selection; source rendered sibling collaboration/layout components with duplicate Page-ID React keys. Distinct keys removed the stale editor and resolved the ticket mismatch without ACL changes. Full targeted scenario passed 2/2, including Page 2 durable text, switching back to Page 1, private access checks, publication/reader and PDF checks. `npm run build` (108 routes), lint, typecheck, and diff check passed. Source `5d4097b63724eecc49793a22924536bce0383098` and Build Report `cb0355bb980b4f9c99cc6dce55ad57fdb4b5666c` are pushed; remote master SHA verified at the documentation commit. Stage 05/overall Goal remain open.
<!-- SECTION:NOTES:END -->

