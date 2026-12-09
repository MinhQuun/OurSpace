---
id: OS-AKJX1C
title: Stage05.43 — Preserve published Reader element layout
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - reader
createdAt: '2026-12-08T10:23:31.955Z'
updatedAt: '2026-12-08T10:29:35.043Z'
completedAt: '2026-12-08T10:29:35.043Z'
timeSpent: 0
---
# Stage05.43 — Preserve published Reader element layout

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 PB-04/D01 layout fidelity: render text/images/stickers/shapes on a common normalized canvas using the editor projection, retaining orientation, background, crop, rotation, layer order and hidden state. Authenticated media delivery and controlled unavailable state remain required. PDF renderer alignment and other Reader modes remain follow-up.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Published Reader preserves normalized geometry, rotation, layer order, hidden elements, orientation and background.
- [x] #2 Image frames preserve crop and use authorized preview/variant endpoints with explicit unavailable fallback.
- [x] #3 Canvas scales as one surface across mobile/desktop; overflowing text remains readable.
- [x] #4 Authenticated desktop/mobile regression verifies published layout and private media/page behavior; lint/typecheck/build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Extract existing editor projection unchanged into shared page-layout module. Add Reader canvas with proportional viewport scaling and controlled image error handling. Replace fragmented published-reader rendering only; keep editor and PDF behavior. Extend authenticated browser assertions for geometry/rotation/z-order and run relevant checks, secret audit, commit/push and report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Shared editor projection extracted unchanged (source equality check passed). Published Reader now renders text/images/stickers/shapes on one proportionally scaled canvas; normalized geometry, array layer order, rotation, hidden state, background and image crop retained. Long text frames scroll with keyboard focus and guidance. Checks passed: lint, typecheck, build 108 routes; authenticated library/Reader desktop+mobile 2/2 (36.4s), media sharing/revocation Reader desktop+mobile 2/2 (10.1s). Synthetic database ourspace_codex_test; image-success UI fixture uses intercepted synthetic PNG bytes, revoked-image request uses actual denied endpoint. This is not new Storage delivery acceptance. First geometry test assumed portrait although fixture created landscape; corrected and rerun. Changed-file audit 9 files, no findings/binaries. PDF layout renderer and complete Reader P0 remain outstanding.
<!-- SECTION:NOTES:END -->

