---
id: OS-7MQQC0
title: Stage05.49 — M01 Reader return to Book Overview
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - reader
  - navigation
createdAt: '2026-12-08T12:47:01.767Z'
updatedAt: '2026-12-08T13:06:29.073Z'
timeSpent: 0
---
# Stage05.49 — M01 Reader return to Book Overview

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete PB-04 Reader overview exit with a clear, accessible route back to the Photobook Library/Book Overview on desktop and mobile, retaining privacy and current reader state.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Reader and editable Book detail provide a keyboard-accessible return path to Book Overview/Photobook Library.
- [ ] #2 Return action remains usable on mobile and does not change book or Page data/permissions.
- [ ] #3 Authenticated desktop/mobile Reader regression, lint, typecheck and build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add a visible return-to-library link near the Book header using the existing /photobooks route and shared backLink style. Extend desktop/mobile two-account Reader E2E to verify destination and visibility; run gates, audit diff, commit/push and report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Inspected the rendered published Reader and confirmed the existing app-level `← Thư viện` link already routes to `/photobooks`, satisfying the proposed return-to-library action. The attempted duplicate control did not appear because it was inserted in the editor detail component while the rendered Reader route uses a separate wrapper; E2E caught this. Reverted the extra control and test edits. No source behavior change is claimed.

Reopened with a focused regression task: the app wrapper already provides `← Thư viện` on the rendered Published Reader, and the existing authenticated Photobook E2E proves the owner/editor return path. Add an assertion and actual return/re-entry on the shared Reader path; then run gates and fresh CI. No duplicate product control is needed.
<!-- SECTION:NOTES:END -->

