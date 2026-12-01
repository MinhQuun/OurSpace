---
id: OS-GS7JGX
title: M02 — Gallery image editor with non-destructive Save Version
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - image-editor
  - variants
  - p0
  - ui
createdAt: '2026-12-01T15:49:12.129Z'
updatedAt: '2026-12-01T16:03:41.687Z'
completedAt: '2026-12-01T16:03:38.612Z'
timeSpent: 862
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - AC-M02-31
  - AC-M02-32
---
# M02 — Gallery image editor with non-destructive Save Version

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add the approved P0 image editor flow from the media Viewer: edit only where the current resource role permits it; crop, rotate, flip, adjust brightness/contrast/saturation, reset to the captured starting recipe, preview, Save Version through the authenticated variant API, and select/read saved variants without mutating the original. Preserve safe failure/retry behavior and verify the complete flow on desktop and mobile.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect current Viewer and image transform contracts. Add a focused editor component/state model with exact recipe serialization and accessible controls. Integrate variant list/read and Save Version APIs into the Viewer, preserve selection of existing fixed variants, and add real PostgreSQL/private Storage desktop/mobile end-to-end coverage for owner/editor, viewer denial, Reset, Save Version, retries, original integrity, and persisted variant selection. Validate, report, commit, and push this UI slice separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation commit a46e5504a66cac56b6b22b2825a7b773da4acd40 pushed and verified on origin/master. Build Report checkpoint 6b263a7183eff33b299d664e863f71b552d6b126 separately pushed and verified. Validation: lint, typecheck, production build, Vitest 54/54, requirement tests 11/11, focused PostgreSQL variant tests 2/2, migration/checksum/runtime provisioning, and local PostgreSQL + private Storage desktop/mobile E2E 2/2. AC-M02-31/32 flow covered. Published-book stability (AC-M02-33) and M01 picker/usage integration remain open.
<!-- SECTION:NOTES:END -->

