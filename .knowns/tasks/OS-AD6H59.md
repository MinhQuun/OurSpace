---
id: OS-AD6H59
title: Stage09.02 — M06 Chuyển Wish thành Goal độc lập
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:30.993Z'
updatedAt: '2026-12-26T09:13:56.100Z'
completedAt: '2026-12-26T09:13:56.100Z'
timeSpent: 0
---
# Stage09.02 — M06 Chuyển Wish thành Goal độc lập

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-02 · AC-M06-10,64. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Giữ nguồn theo quyền, Private mặc định, Planned có chủ đích, mở lại hoặc tạo thêm
- [x] #2 Retry không trùng, rollback và thu hồi quyền giữa phiên
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
09.02 · Giao dịch tạo Goal độc lập và liên kết Wish theo ACL. Draft, Active, Pause, Cancel, lịch sử thay đổi, tiến độ Numeric/Outcome và kiểm tra trạng thái nguồn. Tiếp tục với Task 09.03 và metric liên kết 09.04. Kiểm chứng qua PostgreSQL và E2E A/B.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
09.02: 0350 goals/goal_wishes, conversion giữ Wish gốc, riêng tư mặc định, Planned chỉ khi chủ động có quyền sửa, retry receipt, rollback, sourceIds ẩn khi revoke/trash. test_m06_conversion_atomic_access + conversion.spec.ts desktop/mobile 4/4; integration M06+M05 5/5; E2E bucket-list 16/16.
<!-- SECTION:NOTES:END -->

