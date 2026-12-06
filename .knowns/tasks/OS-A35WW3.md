---
id: OS-A35WW3
title: Stage05.18 — Open and edit every authorized Photobook Page
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - page-manager
  - editor
  - mobile
createdAt: '2026-12-06T06:26:41.892Z'
updatedAt: '2026-12-06T06:32:53.825Z'
completedAt: '2026-12-06T06:32:53.825Z'
timeSpent: 0
---
# Stage05.18 — Open and edit every authorized Photobook Page

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete the Page Manager to Editor P0 path. The detail view currently edits only the first visible Page, so provide a direct, accessible way to open another authorized Page and bind the existing conflict-safe collaboration/editor and M02 media placement to that selected Page. Preserve current ACL filtering, private Page denial, realtime session scoping, version checks, and selection after refresh where safe.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Page Manager lists only the Pages authorized in the current Book projection and offers an accessible open action with an explicit selected state for each listed Page.
- [x] #2 The selected Page controls the Editor and M02 media placement context; switching Pages changes the scoped collaboration identity and preserves independent Page content.
- [x] #3 Fresh PostgreSQL desktop and mobile Playwright coverage opens a non-first Page, edits and verifies its persisted content, switches back without cross-page leakage, and retains private/revoked Page denial.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Add selected Page state to Photobook detail and render the existing Editor/media consumer for that Page. 2. Add accessible open controls to each authorized Page in Page Manager. 3. Extend authenticated browser coverage for mobile/desktop selection and durable Page-specific text. 4. Run lint, typecheck, focused unit and fresh PostgreSQL E2E, then commit/push a narrow change and record evidence in Build Report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Validation: `npm run lint`, `npm run typecheck`, and `npm test` (33 files / 156 tests) passed. A fresh local PostgreSQL database `ourspace_task_a35ww3` was migrated, seeded with synthetic fixtures, and runtime-provisioned. Authenticated Photobook Playwright passed desktop and mobile (2/2): open Page 2, verify scoped collaboration identity, edit and poll durable content on that Page, then switch to Page 1. The existing legacy local DB returned a runtime 503 before test; the isolated fresh DB resolved this environment issue. No production resources or real data were used.
<!-- SECTION:NOTES:END -->

