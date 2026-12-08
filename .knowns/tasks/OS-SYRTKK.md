---
id: OS-SYRTKK
title: Stage04.142 — M02 validate and upload video originals
status: done
priority: high
labels:
  - stage04
  - m02
  - p0
  - video
  - upload
  - desktop-mobile
  - integrity
  - validation
createdAt: '2026-12-08T06:29:01.056Z'
updatedAt: '2026-12-08T06:47:22.052Z'
completedAt: '2026-12-08T06:47:22.052Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - P0-M02-01
---
# Stage04.142 — M02 validate and upload video originals

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Close the newly confirmed M02 P0 upload gap: MediaUploadService currently rejects all video MIME types although the approved M02 BRD requires uploading videos and All Videos browsing. Extend the real authenticated batch upload flow to support only approved video containers, validate file signature/container against declared MIME and original extension, preserve immutable private original bytes and digest, apply existing configured byte cap without inventing a product max duration, and include real desktop/mobile coverage. Reject malformed, mismatched, unsupported, and oversized inputs safely. Re-read the approved M02 BRD and decisions before implementation; assess whether the installed stack can meet container validation requirements without an unapproved production service.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The upload flow accepts the BRD-approved video format(s) supported by the selected validator and registers the exact original metadata and bytes; private original storage and checksum remain immutable.
- [x] #2 Server validation detects actual supported container bytes and rejects MIME/extension mismatches, malformed files, unsupported formats, empty files, and sizes beyond the existing configured cap before marking an upload complete.
- [x] #3 Video upload can use the existing multi-file queue, progress, retry, duplicate-resolution, and registration behavior on desktop and mobile; failed video files do not prevent valid sibling uploads.
- [x] #4 Tests cover valid synthetic video upload through the authenticated API and Storage, malformed/container mismatch and size boundaries, duplicate/retry behavior, and Gallery listing/detail/playback without mocks or real user files.
- [x] #5 The documented duration/codec limits are not invented; any unsupported codec/container boundary is communicated honestly in the Viewer and recorded as an open requirement if it cannot be verified with the available stack.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Re-read the approved M02 upload requirements/decisions and the current review findings. 2. Inspect the existing Upload UI/service, byte validation, media database registration, storage binding and queue retry contracts. 3. Confirm which approved video containers can be safely validated with the installed server stack; if the stack cannot safely meet BRD validation, record the gap and evaluate an in-scope library alternative without adding external production infrastructure. 4. Implement a small complete authenticated video upload slice with exact private-byte integrity and unchanged image behavior. 5. Add service/database and desktop/mobile tests using synthetic valid video plus malformed/type-confusion cases. 6. Run lint/typecheck/relevant tests/build, inspect diff and secrets, update the Build Report, then commit/push a narrow checkpoint and verify origin/master.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented M02 video upload for MP4 and QuickTime/MOV through the existing authenticated batch queue. Intent MIME is paired with the original extension; server validation checks bounded ISO-BMFF atom structure, ftyp brand, a video handler, and non-empty mdat before exact digest/size verification and private Storage finalization. MP4/MOV real HTTP tests used synthetic containers with two synthetic actors and private local Storage; they covered mismatch, malformed payload, authentication/authorization, exact-byte persistence, retry, duplicate resolution/separate choice. Desktop and mobile authenticated upload queue Playwright both passed. Validation: lint, typecheck, Vitest 43 files/213 tests, requirements 18/18, production build 108 routes, video upload HTTP Playwright 1/1, queue UI Playwright 2/2. Container checking is structural, not a codec decoder; no duration quota was invented. Gallery playback fallback remains responsible for unsupported codecs.
<!-- SECTION:NOTES:END -->

