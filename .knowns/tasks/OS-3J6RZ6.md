---
id: OS-3J6RZ6
title: Stage11.03 — M08 Thư và giao theo lịch
status: done
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:07.915Z'
updatedAt: '2026-12-29T02:55:37.940Z'
completedAt: '2026-12-29T02:55:37.940Z'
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
- [x] #1 Draft, Send Now, hẹn giờ, worker độc lập, retry và tranh chấp hủy. QA 04–06
- [x] #2 Bản đã trao bất biến, đính chính, Unread/Opened/Archive và thông báo riêng
- [x] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Draft, Send Now, hẹn giờ, worker độc lập, retry và tranh chấp hủy. QA 04–06. Bản đã trao bất biến, đính chính, Unread/Opened/Archive và thông báo riêng. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.01 · Giao nhận và quyền. Kiểm tra bản làm việc có sẵn với D35/DEC-02, giữ nguyên lifecycle M10, dùng Space mới có đủ consent và yêu cầu xác nhận theo từng nội dung.

11.01 · 0375 m08_run_letters, test_e đã chạy hai phiên, worker offline và lặp notification. Còn follow-up, lịch và UI. Chi tiết trong Docs/BuildReports/Stage-11-Special-Moments.md. Chờ review độc lập.

11.04 · AC-M08-16–30, QA-04–06. Kiểm phiên bản lúc hẹn, giờ địa phương và DST, hộp thư với Archive riêng, liên kết đính chính và Anniversary M05, thử lại sau mất phản hồi. Giữ worker không phụ thuộc phiên và kiểm tra đồng thời.

11.04 · AC nội bộ 1–2. Migration 0382–83, m08_mailbox, m08_compose, m08_schedule_letter, m08_letter_notices. B1–B3 và E trong scripts/m08_workspace_integration.py có 4/4 PASS (47,524 s) kiểm tra hai phiên, hai chiều cùng giờ, mất phiên tác giả, retry sau rollback, thông báo, follow-up, quyền đọc và archive riêng. Bộ workspace 10/10 trước đổi link 0383. delivery-time 3/3. Còn kiểm tra phần mở rộng SM-09, M02, D35 và review độc lập trước khi đóng.

11.04 741550e3 · E2E 8/8 sau sửa bộ lọc Chưa đọc, kiểm tra URL, retry cùng command. 11.05 · SM-09–10, UC-06–09, QA-04–06 và QA-17. Cho phép dừng lịch cũ về nháp, sửa và xác nhận lịch mới. Gắn nguồn M02/Moment khi còn nháp, đổi version, chặn lộ liên kết khi chưa mở hoặc đã thu quyền.

11.05 · B4, W, L PASS. DB 7/7 gồm ACL, worker và D35. Snapshot.spec thử M02 tải lên thực, thư version cũ bị chặn, nguồn chưa có quyền và sau revoke đều bị ẩn. Workspace.spec thử chữ ký, hẹn lại và mở bản mới trên 2 thiết bị. E2E 8/8, 37,2 s. Chưa đóng AC review.

11.19 (33fbf17cf6dcf53887a021344e45337817500c94) · M08 Independent Reviewer = ACCEPT (0 CRITICAL/HIGH/MEDIUM, 7 LOW M08-LOW-01..07 khong chan P0). REV-0084..0090 = VERIFIED_FIXED. Quality #798 (52432153019, attempt 1, head_sha 33fbf17cf6dcf53887a021344e45337817500c94) PASS ca 3 job (postgres 29m 43s, application 20m 32s, verify 2s, tong 29m 51s).
<!-- SECTION:NOTES:END -->

