---
id: OS-MRA3T7
title: Stage09.04 — M06 Linked metrics M03 và Trip M04
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:41.969Z'
updatedAt: '2026-12-26T10:15:40.309Z'
completedAt: '2026-12-26T10:15:40.309Z'
timeSpent: 0
---
# Stage09.04 — M06 Linked metrics M03 và Trip M04

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-06 · AC-M06-19,39–44,54. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 S03 hai metric, lọc và quyền nguồn thời điểm đọc
- [x] #2 Trip status, revoke, unavailable, không tự Completed
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
09.04a · D19 / AC19,39–44,54. Giới hạn phạm vi M03 theo Place, ngày và người tham gia. Đọc trạng thái M04 qua ACL theo phiên, không giữ giá trị cũ hoặc tự xác nhận. Kiểm thử S03, nguồn biến mất và thu hồi bằng PostgreSQL + E2E.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0352 · test_m06_linked_place_visits_and_trip 1/1. S03 2/3 → 2/2, lọc theo ngày, người đã xác nhận, Place và ACL, không hiện số khi ref mất. linked.spec.ts 4/4. M04 Trip Completed còn Active, revoke Trip ẩn ID, tên và số. Đã chạy lại riêng ca M04 6/6 sau timeout tải đầu phiên B trong một lượt desktop.
<!-- SECTION:NOTES:END -->

