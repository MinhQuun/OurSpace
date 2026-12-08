---
id: OS-B780BE
title: Stage04.143 — M02 validate HEIC originals and preview support
status: in-progress
priority: high
labels:
  - stage04
  - m02
  - p0
  - heic
  - upload
  - gallery
  - validation
createdAt: '2026-12-08T06:51:12.765Z'
updatedAt: '2026-12-08T06:51:23.543Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - D01
  - AC-M02-14
---
# Stage04.143 — M02 validate HEIC originals and preview support

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement approved M02 D01 HEIC handling as P0 if the installed stack can validate and decode real HEIC files. Preserve exact private original bytes, verify actual HEIF/HEIC container and full decode server-side, maintain gallery preview/editor/export behavior or a clear owner-authorized original-download fallback, and do not invent resolution, file-size, duration, or product quotas. If no real representative fixture can be validated with available tools, keep the capability explicitly incomplete and document the technical blocker instead of accepting spoofed or placeholder media.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 A real HEIC sample is decoded successfully by the installed server image stack; validation identifies actual bytes rather than trusting filename or MIME.
- [ ] #2 HEIC originals preserve exact bytes, size, MIME metadata, and SHA-256 in private Storage under current authenticated ACLs.
- [ ] #3 Gallery preview and existing edit/export paths either operate on HEIC with real tests or present a clear permitted fallback without claiming unsupported behavior.
- [ ] #4 Malformed HEIC, spoofed MIME/extension, and unauthorized source access are rejected safely.
- [ ] #5 Desktop and mobile upload flows accept HEIC and retain retry, duplicate, and per-file failure isolation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Re-read approved M02 sections 2, 7, 10, 17, and the review summary. 2. Inspect installed Sharp/libvips HEIF/HEIC decode capabilities and locate a legitimate synthetic HEIC fixture without adding an unapproved external service. 3. Design server-side MIME/extension/container validation and full decode while preserving original bytes. 4. Extend the existing upload/gallery paths only when a real decoder test passes; otherwise record the limitation and evaluate in-scope alternatives. 5. Add real upload/storage and desktop/mobile tests, including malformed/mismatched inputs and preview/fallback ACL. 6. Run lint/typecheck/tests/build, inspect diffs/secrets, update Build Report, then commit/push and verify master.
<!-- SECTION:PLAN:END -->

