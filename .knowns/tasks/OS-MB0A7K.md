---
id: OS-MB0A7K
title: Stage04.141 — M02 secure video playback and Viewer fallback
status: done
priority: high
labels:
  - stage04
  - m02
  - p0
  - gallery
  - video
  - viewer
  - authorization
  - desktop-mobile
createdAt: '2026-12-08T06:02:46.179Z'
updatedAt: '2026-12-08T06:23:06.878Z'
completedAt: '2026-12-08T06:23:06.878Z'
timeSpent: 0
fulfills:
  - P0-M02-02
---
# Stage04.141 — M02 secure video playback and Viewer fallback

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Close the M02 All Videos / Media Viewer P0 gap from approved M02 BRD §§6.3 and 9.1. Gallery already filters video but the current Viewer sends video through an image-only preview pipeline. Serve only explicitly supported browser-playable video formats through a same-origin authenticated view route using current View ACL and immutable Storage metadata, without exposing Storage coordinates or requiring canDownload. Recheck View permission and object binding before delivering content. Show a truthful compatibility/error state for formats the browser cannot play, with Download Original only when the existing per-asset permission allows it. Never render image editing controls for video. Validate desktop/mobile and unauthorized/revoked/fallback cases; do not claim full M02 P0 until tests prove real browser playback.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An authorized Gallery Viewer opens an explicitly supported video MIME type using native playback controls; video does not go through the image preview/optimizer or image editor.
- [x] #2 The video view response is same-origin, authenticated, no-store, and uses current View ACL rather than canDownload; it exposes no bucket, object key, signed Storage URL, or credentials, and rechecks ACL plus immutable object binding before delivery.
- [x] #3 If decoding/playback is unsupported or fails, Viewer gives a specific honest message and offers original download only when the existing asset-level canDownload permission is true; otherwise it offers no download route/action.
- [x] #4 Viewer metadata, favorite, context navigation, close/back, and responsive mobile controls continue to work for video, without presenting crop/rotate/image editing actions.
- [x] #5 Tests exercise real browser playback of a small synthetic video, a supported-route ACL/revocation race, denied foreign/private access, unsupported codec fallback with download allowed and denied, and desktop/mobile behavior.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Re-read the current M02 review checkpoint and inspect approved BRD §§6.3, 9.1, and M02 decisions governing video formats, View ACL, private delivery, and original download. 2. Inspect the existing preview/private Storage reader and extend through a purpose-specific server path that allows only supported video MIME types, uses the current view-authorized source resolver, verifies exact stored bytes and rechecks source authorization/binding before delivery. 3. Update the responsive Viewer so video uses native controls when the format is browser-playable, reports decoding/playback failure truthfully, shows permitted Original download only when canDownload is true, and never exposes image editing controls. 4. Add focused service/HTTP, PostgreSQL, and desktop/mobile Playwright coverage with synthetic media, including a real browser playback fixture. 5. Run required project checks, inspect staged diff/secrets, update Build Report, then commit and push a narrow implementation checkpoint followed by its report checkpoint.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented same-origin /api/media/video/{mediaId} and app_internal.read_media_video_source for video/mp4 and video/webm only. Delivery uses the current View ACL, private exact-length/SHA-256 storage read, and a second ACL/object-binding resolution before returning bytes; no Storage coordinates are emitted and original-download permission is independent. Viewer fetches into a short-lived Blob URL, pauses on hidden tabs, keeps native controls and metadata/favorite/navigation, and omits image editing. Unsupported MIME and browser decode failure show an explicit fallback and expose the original download link only when canDownloadOriginal is true. Added route/service unit tests and generated WebM desktop/mobile Playwright against isolated ourspace_e2e_20261208; covered playback, favorite, context navigation, no-session/foreign denial, shared Viewer without download, fallback download allowed/denied, and responsive player width. Checks passed: lint, typecheck, focused Vitest (6/6), requirements (18/18), production build (108 routes), Playwright desktop/mobile (2/2). Existing upload flow still accepts only image MIME types, so users cannot yet upload video from the current UI; create a separate M02 upload task before considering video P0 complete. Production evidence for REV-0015 and other Stage04 P0 work remain open.
<!-- SECTION:NOTES:END -->

