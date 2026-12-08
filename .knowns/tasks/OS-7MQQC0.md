---
id: OS-7MQQC0
title: Stage05.49 — M01 Reader return to Book Overview
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - reader
  - navigation
createdAt: '2026-12-08T12:47:01.767Z'
updatedAt: '2026-12-08T13:32:53.249Z'
completedAt: '2026-12-08T13:32:53.249Z'
timeSpent: 0
---
# Stage05.49 — M01 Reader return to Book Overview

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete PB-04 Reader overview exit with a clear, accessible route back to the Photobook Library/Book Overview on desktop and mobile, retaining privacy and current reader state.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Reader and editable Book detail provide a keyboard-accessible return path to Book Overview/Photobook Library.
- [x] #2 Return action remains usable on mobile and does not change book or Page data/permissions.
- [x] #3 Authenticated desktop/mobile Reader regression, lint, typecheck and build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add a visible return-to-library link near the Book header using the existing /photobooks route and shared backLink style. Extend desktop/mobile two-account Reader E2E to verify destination and visibility; run gates, audit diff, commit/push and report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Inspected the rendered published Reader and confirmed the existing app-level `← Thư viện` link already routes to `/photobooks`, satisfying the proposed return-to-library action. The attempted duplicate control did not appear because it was inserted in the editor detail component while the rendered Reader route uses a separate wrapper; E2E caught this. Reverted the extra control and test edits. No source behavior change is claimed.

Reopened with a focused regression task: the app wrapper already provides `← Thư viện` on the rendered Published Reader, and the existing authenticated Photobook E2E proves the owner/editor return path. Add an assertion and actual return/re-entry on the shared Reader path; then run gates and fresh CI. No duplicate product control is needed.

The app route `src/app/photobooks/[bookId]/page.tsx` already renders the accessible `← Thư viện` link around both editor and Published Reader. Added a shared-Viewer Reader E2E path: assert `/photobooks`, return to the same book, and confirm published content stays readable without editor fields. Also fixed CI #643's transient geometry assertion by awaiting the page-flip animation before measuring. `npx eslint e2e/photobook-ui.spec.ts --max-warnings 0`, `npm run typecheck`, and `npm run build` (108 routes) pass. The targeted local browser run could not reach the new assertions: page-media placement returned HTTP 503 in local setup, including after local Storage started. Source commit f5673358118ca0b9d091d2188a775f539828574e is pushed; Quality Gates #647 is pending for fresh DB-backed desktop/mobile E2E evidence.

Quality Gates run #648 (workflow run 48068145593) passed all steps, including the authenticated Photobook privacy/responsive E2E on desktop and mobile with the Reader exit/re-entry assertion, `npm run test:db`, database runtime, Diary E2E, and auth/auth-HTTP suites. This verifies the return link route, retained shared-Viewer Reader access, and no editor fields after re-entry. Source commit f5673358118ca0b9d091d2188a775f539828574e is included in the successful run.
<!-- SECTION:NOTES:END -->

