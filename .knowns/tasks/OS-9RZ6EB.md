---
id: OS-9RZ6EB
title: M02 — Export ACL-filtered album metadata manifest
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - export
  - authorization
  - p0
createdAt: '2026-12-01T17:07:15.016Z'
updatedAt: '2026-12-01T17:20:32.124Z'
completedAt: '2026-12-01T17:17:03.022Z'
timeSpent: 562
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - AC-M02-55
  - BR-M02-010
  - BR-M02-011
---
# M02 — Export ACL-filtered album metadata manifest

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Deliver a real metadata-only export for one authorized manual album, reusing the existing Gallery read ACL and keyset paging. This is a discrete M02 Export slice; it does not claim file/archive exports or Backup/Restore.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The metadata-only album export uses the current album/media read ACL and includes all permitted pages without a silent 50-item truncation.
- [x] #2 The JSON manifest includes only safe, user-visible M02 metadata and stable media references; it never includes GPS, storage coordinates, hashes, recipes, or private/unreadable items.
- [x] #3 The authenticated export response is a no-store attachment, has a dedicated request budget, and rejects foreign-origin, unauthenticated, duplicate, or unsupported inputs.
- [x] #4 PostgreSQL-backed HTTP tests verify owner and shared viewer scope, revoked/private/trash exclusion, and manifest contents.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect the existing album detail/page API and current Next route conventions. Reuse M02's authorized album page query to construct a bounded-by-pagination JSON manifest that excludes GPS, Storage coordinates, hashes and inaccessible media. Add a same-origin authenticated download endpoint with dedicated budget and no-store headers, then prove owner/shared/revoked/trash/private behavior with PostgreSQL-backed HTTP tests and desktop/mobile affordance only if the existing album view can expose it without changing approved UX.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented authenticated metadata-only album export, paginates every ACL-readable item and rechecks the album/media snapshot before attachment delivery. Migration 0160 and runtime budget applied. Code commit 59c437455ad3c0180ea386bdb5d40bb645e6ffbd and Build Report commit 65cc4679195c59bb69064825667e468a8f61f5c7 are pushed and verified on origin/master. Validation: lint, typecheck, build, Vitest 16/60, requirements 11/11; PostgreSQL HTTP E2E assertions passed for 55 assets/50-item boundary, owner/viewer, revocation/private/trash, invalid/auth and safe manifest. Runner process needed manual interruption after reported pass due Windows local next child; the report records this limitation. This is metadata-only: original/variant file archives, complete export jobs and Backup/Restore remain open.

Additional desktop/mobile UI E2E proof passed 2/2: link and metadata-only privacy notice visible on both viewports, and downloaded filename/JSON verified. UI test commit 8ec307a378f27ac56cbef8f3f7286e058b185237 and report correction 0ed06206f29f3dd11a954d274f5ee1ab151b4e15 are pushed and verified on origin/master. Playwright's Windows server child still required interruption after both passes; no clean runner exit claim.
<!-- SECTION:NOTES:END -->

