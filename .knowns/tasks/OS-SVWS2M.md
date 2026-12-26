---
id: OS-SVWS2M
title: Stage09.08 — M06 Phân trang danh sách và thao tác trên nhóm công việc dài
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T15:13:24.209Z'
updatedAt: '2026-12-26T15:18:04.006Z'
completedAt: '2026-12-26T15:18:04.006Z'
timeSpent: 0
---
# Stage09.08 — M06 Phân trang danh sách và thao tác trên nhóm công việc dài

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
EX-M06-45, BG-02, P0-M06-04/08. Xem thêm hiện bị giới hạn ở 100 mục do chỉ tăng limit mà không đổi offset.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Phân trang kết quả tìm kiếm qua mốc 100 và quay lại trang trước với kiểm tra ACL mỗi lần
- [x] #2 Giới hạn số dòng hiển thị công việc, mốc, lịch sử và kiểm thử sắp xếp qua ranh giới trang, giữ đủ ID
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Dùng limit và offset có sẵn, hiển thị dần danh sách trong chi tiết, sắp xếp trên toàn bộ ID. Kiểm tra Playwright hai kích thước.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
AC1 tasks.spec.ts EX45 kiểm 101 kết quả qua 9 trang và quay lại. recovery.spec.ts kiểm tài khoản B, quyền lọc lại ở search_items mỗi lần. AC2 kiểm thử 21 mốc và 21 công việc, đổi 20 ↔ 21 và so toàn bộ ID. Workspace giới hạn lịch sử 20 dòng/lượt. Playwright desktop/mobile 46/46, 0 bỏ qua.
<!-- SECTION:NOTES:END -->

