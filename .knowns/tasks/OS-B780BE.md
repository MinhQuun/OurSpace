---
id: OS-B780BE
title: Stage04.143 — M02 validate HEIC originals and preview support
status: done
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
updatedAt: '2026-12-08T08:03:16.948Z'
completedAt: '2026-12-08T07:39:03.721Z'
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
- [x] #1 A real HEIC sample is decoded successfully by the installed server image stack; validation identifies actual bytes rather than trusting filename or MIME.
- [x] #2 HEIC originals preserve exact bytes, size, MIME metadata, and SHA-256 in private Storage under current authenticated ACLs.
- [x] #3 Gallery preview and existing edit/export paths either operate on HEIC with real tests or present a clear permitted fallback without claiming unsupported behavior.
- [x] #4 Malformed HEIC, spoofed MIME/extension, and unauthorized source access are rejected safely.
- [x] #5 Desktop and mobile upload flows accept HEIC and retain retry, duplicate, and per-file failure isolation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Re-read approved M02 sections 2, 7, 10, 17, and the review summary. 2. Inspect installed Sharp/libvips HEIF/HEIC decode capabilities and locate a legitimate synthetic HEIC fixture without adding an unapproved external service. 3. Design server-side MIME/extension/container validation and full decode while preserving original bytes. 4. Extend the existing upload/gallery paths only when a real decoder test passes; otherwise record the limitation and evaluate in-scope alternatives. 5. Add real upload/storage and desktop/mobile tests, including malformed/mismatched inputs and preview/fallback ACL. 6. Run lint/typecheck/tests/build, inspect diffs/secrets, update Build Report, then commit/push and verify master.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Verified on 2026-12-08. Real CC0 HEIC fixture passes full server decode, exact private original byte/MIME/size/SHA preservation, preview and WebP edit-variant tests, MIME/extension mismatch and malformed-input rejection, owner ACL denial, and desktop/mobile authenticated upload UI. Follow-up fixed HEIC/HEIF ZIP export filenames and added MediaExportWorker regression asserting exact original bytes and manifest; focused worker suite 11/11, lint and typecheck passed. Source commit 3c336a7451d236db62ef5ef47cbe287e44434911 plus export fix 7135dfd90adf8f0783936615c70a093637b7b48f are pushed to master. Quality gates run #613 is still running after build/E2E and npm audit passed; follow-up run #614 is pending. Stage 04 remains incomplete due independent review/production evidence and other M02 gaps.


Follow-up CI confirmation: GitHub Quality gates run #615 completed SUCCESS for report commit c9ead9ceadc919966dc7767d88b440c5f86a8251; all workflow steps passed (lint, typecheck, Vitest, requirements, repository audit, npm audit, build, E2E, database/runtime, Photobook/Diary, auth HTTP, cleanup). The earlier run #613 also completed SUCCESS; run #614 was canceled when the report commit superseded it.
<!-- SECTION:NOTES:END -->

