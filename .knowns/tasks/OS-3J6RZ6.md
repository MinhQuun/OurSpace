---
id: OS-3J6RZ6
title: Stage11.03 — M08 Thư và giao theo lịch
status: in-progress
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:07.915Z'
updatedAt: '2026-12-27T14:34:52.261Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.03 — M08 Thư và giao theo lịch

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-03 · AC-M08-16–30 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Draft, Send Now, hẹn giờ, worker độc lập, retry và tranh chấp hủy. QA 04–06
- [ ] #2 Bản đã trao bất biến, đính chính, Unread/Opened/Archive và thông báo riêng
- [ ] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Draft, Send Now, hẹn giờ, worker độc lập, retry và tranh chấp hủy. QA 04–06. Bản đã trao bất biến, đính chính, Unread/Opened/Archive và thông báo riêng. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.01 · Giao nhận và quyền. Kiểm tra bản làm việc có sẵn với D35/DEC-02, giữ nguyên lifecycle M10, dùng Space mới có đủ consent và yêu cầu xác nhận theo từng nội dung.

11.01 · 0375 m08_run_letters, test_e đã chạy hai phiên, worker offline và lặp notification. Còn follow-up, lịch và UI. Chi tiết trong Docs/BuildReports/Stage-11-Special-Moments.md. Chờ review độc lập.
<!-- SECTION:NOTES:END -->

