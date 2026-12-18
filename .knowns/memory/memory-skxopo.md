---
id: skxopo
title: PDF page counts alone do not prove Canvas content is printed
key: pdf-page-counts-alone-do-not-prove-canvas-content-is-printed
layer: project
category: failure
status: active
confidence: high
lastVerified: '2026-12-13T04:23:51.988Z'
sources:
  - src/modules/photobooks/features/books/pdf-export/pdf-export.module.css (.page print rule)
  - e2e/photobooks/books/image-style.spec.ts
  - '@task-OS-QHVKE9'
tags:
  - photobooks
  - pdf
  - playwright
createdAt: '2026-12-13T04:23:51.988Z'
updatedAt: '2026-12-13T04:23:51.988Z'
---

The image-appearance E2E regression reproduced blank Photobook PDFs even though PDF headers and page counts were valid: print pages used width:auto inside a centered document, so pages containing absolutely positioned Canvas layers shrank to width 0. The print .page rule now uses width:100%. Verify actual content/graphics and nonzero print canvas geometry, as image-style.spec.ts does, rather than treating page counts as content proof.
