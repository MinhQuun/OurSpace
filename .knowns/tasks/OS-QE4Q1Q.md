---
id: OS-QE4Q1Q
title: Stage14.05 — M10 Không báo thành công khi mới xác minh manifest
status: done
priority: high
labels:
  - stage14
createdAt: '2026-12-30T07:01:03.058Z'
updatedAt: '2026-12-30T07:12:11.210Z'
completedAt: '2026-12-30T07:12:11.210Z'
timeSpent: 0
---
# Stage14.05 — M10 Không báo thành công khi mới xác minh manifest

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Job personal đã xác minh vẫn pending, không có completed_at và không thay dữ liệu, replay an toàn. Giao diện desktop và mobile tách xác minh khỏi thực thi, D31 và từ chối truy cập trái quyền vẫn đạt
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Job personal đã xác minh vẫn pending, không có completed_at và không thay dữ liệu, replay an toàn
- [x] #2 Giao diện desktop và mobile tách xác minh khỏi thực thi, D31 và từ chối truy cập trái quyền vẫn đạt
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Kiểm thử âm trước sửa, migration tăng dần, replay và UI trên cả hai nền tảng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
REV-0114. Test trước migration FAIL completed|t|f, sau migration 0001 PASS pending|t|t, replay, permissions D31, upgrade và replay. Playwright storage-backup.spec.ts 3/3 trên Chromium desktop, Pixel 7 và WebKit iPhone 14 mô phỏng với PostgreSQL tạm riêng. review_recovery ACCEPT. Không tính E2E-30.
<!-- SECTION:NOTES:END -->

