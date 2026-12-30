---
id: OS-TMVJX1
title: M02 — Add bounded image transform kernel for variants
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - variants
  - p0
createdAt: '2026-12-01T15:00:23.733Z'
updatedAt: '2026-12-30T00:24:48.621Z'
completedAt: '2026-12-01T15:07:33.913Z'
timeSpent: 410
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
---
# M02 — Add bounded image transform kernel for variants

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement and test the server-side image transformation kernel required by ML-08. This is a foundational slice only; it does not complete Media Editor P0 because Save Version persistence, Gallery/Viewer UI, permissions, linked-content invariants and desktop/mobile AC-M02-31..33 remain open.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A strict, bounded image edit recipe supports crop, rotation, horizontal/vertical flip, brightness, contrast and saturation for supported still-image MIME types.
- [x] #2 Transformation validates the actual image, dimensions and crop geometry; invalid, unsupported, oversized or malformed input is rejected before producing a result.
- [x] #3 Rendering creates a new output without mutating input bytes and strips embedded metadata from the derived output.
- [x] #4 Focused tests exercise actual Sharp image output for geometry/color operations and validation failures; task/report explicitly keep full editor P0 incomplete.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Read ML-08 and AC-M02-31..33 plus the current private binary and upload architecture. Inspect existing migration conventions, object storage abstraction and authorization flow. Implement versioned variant metadata and bounded still-image transformation persistence, with rollback/compensation for storage failures. Add real PostgreSQL and HTTP tests, validate lint/typecheck/build, update Build Report, commit and push separately from the code changes if the report is a separate checkpoint.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Completed transformer slice. Five real Sharp image tests pass; lint, typecheck, and production build pass. Code commit 9c2f92cf1606edf6d2faa3d328a474c0c2c66c26 and Build Report commit d0ab9c2a939f4b0aed85b21d16852cda33c3e912 are both pushed; remote master verified at the latter. Full Media Editor P0 remains open.

Đối chiếu lại 9c2f92cf và d0ab9c2a. image-variant.test.ts kiểm crop, flip, màu, malformed, giới hạn và loại metadata bằng Sharp. Không quy toàn bộ Editor cho mốc kernel. UI thuộc OS-GS7JGX.
<!-- SECTION:NOTES:END -->

