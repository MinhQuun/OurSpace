---
id: OS-P21KPR
title: M02 — Owner-authorized original download from Gallery Viewer
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - download
  - p0
  - authorization
createdAt: '2026-12-01T16:05:51.109Z'
updatedAt: '2026-12-01T16:21:42.514Z'
completedAt: '2026-12-01T16:21:38.959Z'
timeSpent: 923
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - BR-M02-034
  - BR-M02-035
---
# M02 — Owner-authorized original download from Gallery Viewer

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the P0 Download Original path for the resource owner in Gallery Viewer. Resolve only an owned original through PostgreSQL, stream it from private Storage with integrity validation and current-ACL recheck, return no-store attachment bytes without storage coordinates, and show the approved EXIF/GPS notice before download. Shared viewer/editor roles remain denied until an explicit canDownload grant exists.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Only the owner can resolve and download the original M02 binary; shared viewer/editor access alone returns indistinguishable not-found, and a revoked owner session or changed binding after Storage I/O releases no bytes.
- [x] #2 Authorized download returns the exact integrity-verified original as a private no-store attachment with a safe filename; response reveals no storage coordinates and the UI warns that original metadata may contain EXIF/GPS before starting.
- [x] #3 Real local PostgreSQL/private Storage tests cover owner allow, shared and foreign denial, post-read revoke, and desktop/mobile UI parity.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect current M10 ACL/read functions and private Storage stream boundaries. Add a dedicated owner-only original resolve and request budget; implement authenticated download route with post-Storage authorization/binding recheck and safe Content-Disposition; surface a role-aware Viewer action with the EXIF/GPS warning; add real PostgreSQL/private Storage HTTP desktop/mobile tests for owner success, viewer/editor denial and exact original bytes. Validate, report, commit, and push this API/UI slice separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented and pushed owner-only original download. Code 0347b7fbb1213356d1985d94081892a2be29d9d5; PostgreSQL/Storage test coverage 594e48c4cf4ec8c07ba9c6aa416d0a93feb225e2; Build Report update follows. Owner, shared viewer, foreign account, and owner-session revoke during private Storage I/O are tested. Shared canDownload grants remain a separate M02 P0 gap because resource_grants has no download bit.
<!-- SECTION:NOTES:END -->

