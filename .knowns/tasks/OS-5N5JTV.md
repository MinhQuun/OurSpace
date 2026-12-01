---
id: OS-5N5JTV
title: Select all media across Gallery result pages
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - bulk-actions
  - pagination
createdAt: '2026-12-01T13:52:39.715Z'
updatedAt: '2026-12-01T14:09:57.762Z'
completedAt: '2026-12-01T14:09:30.016Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - AC-M02-15
---
# Select all media across Gallery result pages

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Make Gallery multi-select's select-all action cover every ACL-filtered item in the current query scope, not only loaded cards, by following authenticated keyset pages while fetching only list metadata. Keep the query scope unchanged and avoid duplicate IDs/cursor loops; surface failures without clearing the current selection. Acceptance: desktop and mobile DB-backed test with 51 readable assets verifies page one renders 50, select-all requests the remaining page, and all 51 are selected; lint, typecheck, build pass.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented in Gallery and pushed on master (commit pending report checkpoint). Select All now follows the same authenticated keyset query through every page, rejects repeated IDs/cursors and keeps current selection on fetch error; list results provide metadata/IDs only. Every per-item bulk action now processes selected IDs even when those cards were not loaded in the initial page. Validation: lint, typecheck, production build PASS. PostgreSQL-backed Playwright desktop/mobile tests PASS 4/4; a 51-asset fixture verifies page two is requested, all 51 are selected, and all 51 favorites persist. Fixture temporarily raises only the local media_share budget and restores it in finally. Existing bulk favorite/tag/album tests remain PASS.

 Implementation commit `e636da8926c1747a21d5745d62ba56d99e2d0fb0` (`feat(m02): select all gallery result pages`) PUSHED to origin/master; exact remote SHA verified.
<!-- SECTION:NOTES:END -->

