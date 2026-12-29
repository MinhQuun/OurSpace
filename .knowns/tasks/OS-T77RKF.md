---
id: OS-T77RKF
title: Stage11.06 — M08 Mở Capsule và thông báo theo người nhận
status: done
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:22.308Z'
updatedAt: '2026-12-29T02:55:38.733Z'
completedAt: '2026-12-29T02:55:38.733Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.06 — M08 Mở Capsule và thông báo theo người nhận

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-06 · AC-M08-52–55,60–65,73 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Mở rộng OS-BM1H60 cho A+B, clock server, ACL, Countdown, URL và tệp. QA 11,13
- [x] #2 Job cũ, hủy, revoke, cạnh tranh mở và lỗi thông báo. QA 14, OP-02
- [x] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Mở rộng OS-BM1H60 cho A+B, clock server, ACL, Countdown, URL và tệp. QA 11,13. Job cũ, hủy, revoke, cạnh tranh mở và lỗi thông báo. QA 14, OP-02. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.01 · Giao nhận và quyền. Kiểm tra bản làm việc có sẵn với D35/DEC-02, giữ nguyên lifecycle M10, dùng Space mới có đủ consent và yêu cầu xác nhận theo từng nội dung.

11.01 · 0373,0376,0378. test_c, snapshot.spec.ts và workspace.spec.ts xác minh quyền từng người và kiểm tra lại trước khi trả ảnh. Còn thông báo, Open khi mất file và race. Chi tiết trong Docs/BuildReports/Stage-11-Special-Moments.md. Chờ review độc lập.

11.07 · AC-46–59, QA-09,12,17,20. Cho lưu nháp thiếu giờ, hoàn chỉnh sau. Dùng expectedVersion và khóa khi thay đổi item/recipient/cộng tác viên, hiển thị nháp cho đúng cộng tác viên, xác nhận lại mỗi revision, cập nhật lựa chọn M02/M05, kiểm tra DST và retry Seal. Tiếp theo Unlock và cách phát thông báo.

11.07 · C3 kiểm tra từ chối cả ảnh và WebM trước giờ, sau mở nhận đúng byte WebM, kiểm tra lại quyền thu hồi ảnh. Không tính là xong đồng hồ/worker. Còn Countdown, hủy và cạnh tranh Open, thông báo in-app, kiểm tra thiếu file khi Open và review.

11.09 · D19–20, AC-50,60–64,73, SM-18. Lập lịch mở nguyên tử cho Capsule M05 và M08. Kiểm tra tại đúng hạn và trên từng thông báo M10, D35, tránh phát trùng sau lỗi, hủy, thu quyền, tác vụ cũ, phiên độc lập. Không cấp grant nội dung mới. Sau đó hoàn thiện Gallery, Countdown và Open.

11.09 · 0394–95, test_f_capsule_due_boundary_notices_and_races, test_z và workspace.spec.ts. Lỗi ghi lịch rollback Seal, lỗi ghi thông báo không làm mất quyền. Hai worker, Cancel/Open đúng hạn, Revoke/Open, thu hồi thông báo và số đếm, retry. M05/M10 3/3, M08 desktop/mobile 8/8. Chưa nghiệm thu độc lập, còn UI hủy, Countdown và kiểm tra mất tệp khi Open.

11.10 · SM-17, UC-17–18, AC-52–55,60–63, QA-11,13,17,20. Tải và xác thực tệp trước khi mở, kiểm quyền và phiên bản lần cuối, tránh ghi nhận đọc nếu trình duyệt chưa nhận được nội dung, thử lại sau lỗi kết nối. Kiểm tra ảnh và WebM, mất tệp và người nhận độc lập.

11.10 · 0396, m08_open_plan và m08_checked_capsule kiểm tra quyền và đọc tệp trước khi xác nhận mở. Runtime không còn gọi trực tiếp act_on_time_capsule. Workspace 15/15, reveal 4/4, M08 8/8 desktop/mobile có mất phản hồi prepare/open và mất video thật. Lint, typecheck, build, unit 403/403, requirements 18/18 đạt. Chưa đóng AC. Kế hoạch 11.11 · Gallery nhận riêng, Countdown chỉ thời điểm do tác giả chọn công bố, lưu trữ riêng sau mở và thử với hai tài khoản, giờ giả, thu quyền, Disconnect.

11.11 · 0397–98, m08_capsule_inbox, m08_archive_capsule, CapsuleInbox. H kiểm danh sách không lộ Secret, Countdown chỉ giờ, user ngoài cặp, lưu trữ cá nhân và đọc không đổi phiên bản hộp M05. W, snapshot kiểm bàn phím, giờ giả, link, Frozen, hai tài khoản. M08 16/16 PostgreSQL, reveal 4/4, M05/06/10 4/4. Desktop/mobile M08 8/8, M05 4/4. Unit 403/403, requirements 18/18, lint/typecheck/build đạt. Còn review độc lập. 11.12 · OS-T77RKF và OS-03C1EG, D19, AC-64, UC-20. Tách quản lý hủy khỏi quyền nhận. Chỉ hiển thị yêu cầu cho đồng tác giả đã ký đúng bản niêm phong. Khóa xác nhận theo Space và phiên bản, vô hiệu hóa phiếu cũ khi kết nối lại. Kiểm tra đồng thuận, không đồng ý, lỗi mạng, retry và worker. Giữ OP-02 mở.

11.12 · 0399–0400, m08_decide_cancellation, m08_cancellation_cards và cancellation.spec.ts. Bỏ sót spec do testMatch đã liệt kê từng tệp. Sửa cả hai project, --list đủ 10 ca không lặp, kiểm tra DB mới 10/10 desktop/mobile. Lỗi mạng sau khi đồng ý hủy không báo hoàn thành giả. Chặn đường cũ cho hộp chung. Hồi quy PostgreSQL 16/16 workspace + 4/4 Reveal + 4/4 liên module, E2E M05 4/4. OP-02 và review độc lập còn mở, chưa đóng task.

11.19 (33fbf17cf6dcf53887a021344e45337817500c94) · M08 Independent Reviewer = ACCEPT (0 CRITICAL/HIGH/MEDIUM, 7 LOW M08-LOW-01..07 khong chan P0). REV-0084..0090 = VERIFIED_FIXED. Quality #798 (52432153019, attempt 1, head_sha 33fbf17cf6dcf53887a021344e45337817500c94) PASS ca 3 job (postgres 29m 43s, application 20m 32s, verify 2s, tong 29m 51s). Ghi chu OP-02: POLICY_BLOCKED cho ngoai le huy don phuong hop chung khi mot ben offline/phan doi (khong tu huy, giu nguyen Seal).
<!-- SECTION:NOTES:END -->

