---
id: li1opz
title: M02 checks downloads on one effective grant after reconnect
key: m02-checks-downloads-on-one-effective-grant-after-reconnect
layer: project
category: pattern
status: active
lastVerified: '2026-12-30T02:04:47.130Z'
sources:
  - db/migrations/0430_media_active_grant_and_dependency_fixes.sql
  - scripts/integration_cases/media_items.py
  - '@task-OS-S6YG2S'
tags:
  - m02
  - media
  - acl
createdAt: '2026-12-30T02:04:47.130Z'
updatedAt: '2026-12-30T02:04:47.130Z'
---

app_internal.media_actor_can_export chỉ lấy can_download từ grant ưu tiên của app_internal.media_effective_grants. Khi ghép đôi lại, Viewer Active không được hưởng quyền tải của Editor ở Space Frozen. Frozen đơn lẻ trong cửa sổ xử lý vẫn cho đọc theo grant và chặn ghi. Regression nằm tại test_m02_active_grant_precedence_and_dependency_summary và e2e/media-library/gallery/acceptance.spec.ts.
