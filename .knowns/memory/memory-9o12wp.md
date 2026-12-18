---
id: 9o12wp
title: Photobook mutation services must map sanitized database failure reasons
key: photobook-mutation-services-must-map-sanitized-database-failure-reasons
layer: project
category: failure
status: active
confidence: high
lastVerified: '2026-12-12T09:23:51.223Z'
sources:
  - 'src/modules/photobooks/service.server.ts: PhotobookService.updatePageText, PhotobookService.setPageShapeStyle, mapLeaseDatabaseError'
  - src/modules/photobooks/service.test.ts
  - '@task-OS-W7EAZY'
  - '@task-OS-AKZH4H'
tags:
  - photobooks
  - database
  - error-mapping
createdAt: '2026-12-12T09:23:51.223Z'
updatedAt: '2026-12-12T09:23:51.223Z'
---

The database adapter wraps SQLSTATE errors in DatabaseUnavailableError and exposes a sanitized reason. Photobook code that checked only the raw code returned503 for a real denied or conflicting mutation. PhotobookService.updatePageText, setPageShapeStyle and lease error handling now map denied/conflict/invalid_input to AuthProviderError. Regression cases use the actual DatabaseUnavailableError class; database-backed recovery and concurrent editing exposed the original errors. Preserve that reason mapping when adding or changing mutation methods.
