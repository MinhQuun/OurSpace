---
id: OS-SA01KX
title: Stage05.44 — Preserve PDF canvas geometry and detect layer overflow
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - pdf
createdAt: '2026-12-08T10:31:07.989Z'
updatedAt: '2026-12-08T10:36:16.659Z'
completedAt: '2026-12-08T10:36:16.659Z'
timeSpent: 0
---
# Stage05.44 — Preserve PDF canvas geometry and detect layer overflow

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Align PDF export with shared saved element projection, normalized placement, order, rotation, crop, and portrait/landscape proportions. Keep current authorization, image failures and unsupported-content gating; detect overflowing text frames before allowing print.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 PDF layers preserve saved geometry, rotation, order, hidden state and image crop using the shared projection.
- [x] #2 Preview and printed portrait/landscape canvases scale proportionally into the printable page.
- [x] #3 Long text overflow blocks printing; image errors, unsupported elements and current permission checks still gate export.
- [x] #4 Lint/typecheck/build and authenticated desktop/mobile PDF regressions including actual PDF bytes pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add PDF canvas presentation with fixed design coordinates and screen/print scaling. Replace flow rendering; extend overflow measurement to individual text frames. Verify actual PDF page count/size, ACL filtering, image retry and saved geometry. Audit changes, commit/push, verify remote and update report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
PDF canvas uses shared element projection, 800px design coordinates, normalized placement, rotation/order/hidden/crop, and separate proportional screen/print scaling. Preflight checks each text frame and rotated layer bounds; existing permission rechecks, unsupported-content and image-error gates retained. Lint/typecheck/build 108 routes passed; final edited test ESLint/typecheck passed. Authenticated desktop/mobile journey 2/2 (35.8s), including actual three-page landscape PDF bytes, private Page filtering, denied/retried image, typography, normalized shape layout, long text and rotated-image overflow denial. Prior fixture retained 83%-width image rotated 90deg beyond page; added explicit expected denial, then moved synthetic image inside before asserting successful export. Changed-file heuristic scan: seven files, no findings/binaries. UI image fixture uses synthetic intercepted PNG; no production services/data. Whole M01 and full Goal remain incomplete.
<!-- SECTION:NOTES:END -->

