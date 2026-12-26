---
id: OS-9JZWTC
title: Stage09.04 — M06 Đồng bộ deadline và mốc với Calendar M05
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:43.567Z'
updatedAt: '2026-12-26T10:16:06.517Z'
completedAt: '2026-12-26T10:16:06.517Z'
timeSpent: 0
---
# Stage09.04 — M06 Đồng bộ deadline và mốc với Calendar M05

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-06 · AC-M06-48–50. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 S06 một Event khi retry và đổi ngày, lỗi sync và xử lý lại
- [x] #2 Unlink, Event bị xóa và ACL độc lập
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
09.04b · D17, S06, AC48–50. Cùng mốc 09.04 với OS-MRA3T7. Chủ Goal tạo một Event M05 riêng tư cho hạn hoặc mốc. Cập nhật qua API DB của M05, kiểm tra version, lỗi chờ retry, chặn đọc nếu thiếu ACL và gỡ không xóa. Thử tranh chấp ngày và trash nguồn, hồi quy lịch và Playwright.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0353 · test_m06_calendar_deadline_sync_and_unlink đạt với retry, hai lần đổi ngày, milestone, conflict, kiểm tra revision và ACL, gỡ, xóa Event. calendar.spec.ts S06 desktop + mobile 2/2. Không tạo Event thứ hai, không tự ghi đè lịch nguồn.
<!-- SECTION:NOTES:END -->

