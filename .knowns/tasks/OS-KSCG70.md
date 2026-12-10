---
id: OS-KSCG70
title: Stage04.144 — make Gallery and Viewer browser tests honor isolated databases
status: in-progress
priority: high
labels:
  - stage04
  - m02
  - p0
  - gallery
  - viewer
  - e2e
  - database
createdAt: '2026-12-10T04:52:23.063Z'
updatedAt: '2026-12-10T04:59:58.189Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M02 §2.1
  - M02 §5
  - P0-M02-02
---
# Stage04.144 — make Gallery and Viewer browser tests honor isolated databases

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Gallery/Viewer Playwright tests must use the same OURSPACE_E2E_DATABASE as the Next test server so P0 evidence runs against a fresh migrated synthetic database. The authenticated mobile bulk-selection flow also exposes a real hit-target overlap: the Gallery area/input can cover the bulk action buttons, making M02 P0 bulk actions unreachable on a phone viewport.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 All targeted Gallery/Viewer E2E direct PostgreSQL connections honor OURSPACE_E2E_DATABASE with the local fallback.
- [ ] #2 On mobile, multi-select favorites, retry, tag and album controls do not overlap Gallery content and remain operable by touch/keyboard.
- [ ] #3 Fresh isolated database desktop/mobile Gallery and Viewer Playwright suite passes; authorization, partial failures/retries and persistence assertions remain intact.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Identify all direct PostgreSQL connections in the Gallery/Viewer E2E files. 2. Update those specs to select OURSPACE_E2E_DATABASE consistently with the application global setup. 3. Run Gallery and Viewer desktop/mobile tests against a fresh isolated database with current migrations, synthetic seed and runtime grants. 4. Run lint/typecheck and relevant test gates, inspect diff/secrets, update Stage04 report, commit with Stage/Related trailers, push master and verify remote SHA.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Initial isolated DB run uncovered that six specs hardcoded `ourspace`. After replacing with the test DB selector, desktop Gallery/Viewer and mobile capture filter/pagination/smart collections/image/video checks passed. The mobile bulk selection test now reproduces a blocked click: Gallery section or tag input intercepts the `Gắn nhãn đã chọn` button. Inspecting the browser trace and actual CSS/layout; do not weaken the assertion.
<!-- SECTION:NOTES:END -->

