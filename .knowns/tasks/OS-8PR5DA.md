---
id: OS-8PR5DA
title: Stage14.06 — M10 Ẩn mục đã xóa khỏi Thùng rác theo quyết định PO
status: done
priority: high
labels:
  - stage14
createdAt: '2026-12-30T07:01:05.009Z'
updatedAt: '2026-12-30T07:52:01.133Z'
completedAt: '2026-12-30T07:52:01.133Z'
timeSpent: 0
---
# Stage14.06 — M10 Ẩn mục đã xóa khỏi Thùng rác theo quyết định PO

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Xóa thường giữ Trash 30 ngày, thao tác ẩn có xác nhận và giữ bản ghi trong database. Kiểm quyền chủ sở hữu, từ chối truy cập hoặc phục hồi trái phép sau ẩn, giữ Seal, lịch sử và dữ liệu đối tác
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Xóa thường giữ Trash 30 ngày, thao tác ẩn có xác nhận và giữ bản ghi trong database
- [x] #2 Kiểm quyền chủ sở hữu, từ chối truy cập hoặc phục hồi trái phép sau ẩn, giữ Seal, lịch sử và dữ liệu đối tác
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
PO 30/12 yêu cầu giữ dữ liệu trong DB khi xóa vĩnh viễn. Rà tất cả thao tác purge, sửa đường người dùng và kiểm thử hồi quy.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
OP-01 PO 30/12: migration 0002_hide_expired_trash.sql, runtime revoked from 3 physical purge functions, batch limited to visible confirmed IDs (<=100), M06 writes trash.item.hide receipt+audit. review_policy ACCEPT. Verified: PG 4/4 (51.22s), build 4w 182/182 (15.56s), Playwright 12/12 desktop/Pixel 7 (38.28s), check_quality PASS (18.84s), lint PASS (55.01s), typecheck PASS (8.15s), unit 426/426 (12.64s), requirements 27/27 (2.78s), recovery:artifact 5/5 (0.81s).
<!-- SECTION:NOTES:END -->

