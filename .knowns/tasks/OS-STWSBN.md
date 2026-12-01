---
id: OS-STWSBN
title: Gallery batch remove selected media from album
status: done
priority: high
labels:
  - stage04
  - M02
  - gallery
createdAt: '2026-12-01T13:49:40.633Z'
updatedAt: '2026-12-01T13:50:31.873Z'
completedAt: '2026-12-01T13:50:31.873Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - AC-M02-19
---
# Gallery batch remove selected media from album

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Extend the Gallery multi-select workflow so an owner/editor can remove selected readable media from an editable album via the existing authenticated membership command. Preserve the original media and all other memberships. Report partial per-item failures and retry only failed media with the same command ID. Acceptance: desktop and mobile DB-backed test covers one failed request, successful item persistence, retry idempotency, failed-only retry, source retention, and unrelated album membership retention.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented and pushed `6fa5b0d8c43e30f65d3cc1dbb263018a2d760b38` on master. Lint, typecheck, production build PASS. PostgreSQL-backed Playwright test on desktop and mobile PASS (2/2); verifies per-item partial success, failure-only retry with identical command ID, source retention and unrelated shared-copy album memberships. AC-M02-19 slice complete; Gallery bulk selection remains limited to loaded ACL-filtered results.
<!-- SECTION:NOTES:END -->

