---
id: OS-BTPBN7
title: Stage09.08 — M06 Quyền nguồn, dữ liệu xuất và thông báo giao việc
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T15:07:11.028Z'
updatedAt: '2026-12-26T15:17:55.672Z'
completedAt: '2026-12-26T15:17:55.672Z'
timeSpent: 0
---
# Stage09.08 — M06 Quyền nguồn, dữ liệu xuất và thông báo giao việc

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
D16,19–21, P0-M06-04,06–08. Theo L1/L2 sau review 09.07 và ACL khi gửi thông báo.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Giữ liên kết bị ẩn khi sửa metadata, không cho phép đoán ID hoặc đổi nguồn trái quyền. Lọc phạm vi trước khi tải nguồn.
- [x] #2 Xuất không có định danh tài khoản lồng nhau. Thông báo giao việc kiểm tra quyền khi tạo và xem, số đếm đúng khi thu hồi.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Kiểm tra ACL khi giao việc, chỉ tạo thông báo trong ứng dụng theo thiết lập M10. Hồi quy định nghĩa, chọn nguồn và lọc dữ liệu cá nhân khi xuất.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0357 · AC1 test_m06_linked_place_visits_and_trip và linked.spec.ts cho sửa tên giữ Trip ẩn, từ chối gửi ID và đổi điều kiện trái quyền. board_options lọc ứng viên theo từng nguồn và ACL. AC2 test_m06_confirmation_achievement_reopen so cả hai đường xuất, test_m06_assignment_notifications_acl_and_preferences kiểm tra cấp, hủy, tắt thông báo và số chưa đọc. PostgreSQL 13/13, Playwright 46/46 gồm S01, S07 hai thiết bị.
<!-- SECTION:NOTES:END -->

