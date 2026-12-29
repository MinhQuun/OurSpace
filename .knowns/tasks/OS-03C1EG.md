---
id: OS-03C1EG
title: Stage11.07 — M08 D35 và đồng thuận từng nội dung
status: done
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:27.756Z'
updatedAt: '2026-12-29T02:55:38.984Z'
completedAt: '2026-12-29T02:55:38.984Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.07 — M08 D35 và đồng thuận từng nội dung

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-07 · AC-M08-45,60,63,72,73,76 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Disconnect, hết 30 ngày, Closed, Reconnect không tự trao, xác nhận đúng mục và phiên bản
- [x] #2 Gate M09 theo Opened và quyền, worker cũ không phát lại, kiểm thử sát hạn
- [x] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Disconnect, hết 30 ngày, Closed, Reconnect không tự trao, xác nhận đúng mục và phiên bản. Gate M09 theo Opened và quyền, worker cũ không phát lại, kiểm thử sát hạn. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.01 · Giao nhận và quyền. Kiểm tra bản làm việc có sẵn với D35/DEC-02, giữ nguyên lifecycle M10, dùng Space mới có đủ consent và yêu cầu xác nhận theo từng nội dung.

11.01 · 0373 m08_resume_item. test_z và workspace.spec.ts trên desktop/mobile xác minh Space mới không tự giao, cần consent từng mục. Còn hạn 30 ngày, M09 và các biên thời gian. Chi tiết trong Docs/BuildReports/Stage-11-Special-Moments.md. Chờ review độc lập.

11.06 · test_z_d35_pause_and_reconnect_requires_both_consents qua 31 ngày trên m08_now DB dùng một lần. Thư, Surprise và Capsule vẫn bị chặn. Người nhận không thay chủ sở hữu xác nhận gửi lại. Reconnect sang Space mới chưa cấp lại quyền. Cần kiểm thêm giai đoạn Closed/Archived, sát giờ và hợp đồng M09.

11.09 · D19–20, AC-50,60–64,73, SM-18. Lập lịch mở nguyên tử cho Capsule M05 và M08. Kiểm tra tại đúng hạn và trên từng thông báo M10, D35, tránh phát trùng sau lỗi, hủy, thu quyền, tác vụ cũ, phiên độc lập. Không cấp grant nội dung mới. Sau đó hoàn thiện Gallery, Countdown và Open.

11.09 · test_g_capsule_disconnect_boundary_and_closed_space PASS tại −1, 0, +1 microsecond, Frozen, 30 ngày, Archived và Closed. test_z và workspace.spec.ts kiểm tra worker và liên kết thông báo M10 trước, sau xác nhận trên Space mới. Còn kiểm tra quyền M09 và vòng đời hủy chung, chưa có review độc lập.

11.12 · OS-T77RKF và OS-03C1EG, D19, AC-64, UC-20. Tách quản lý hủy khỏi quyền nhận. Chỉ hiển thị yêu cầu cho đồng tác giả đã ký đúng bản niêm phong. Khóa xác nhận theo Space và phiên bản, vô hiệu hóa phiếu cũ khi kết nối lại. Kiểm tra đồng thuận, không đồng ý, lỗi mạng, retry và worker. Giữ OP-02 mở.

11.12 · 0399 liên kết phiếu hủy với revision đã niêm phong và Space mới. Ca z đưa hai hộp qua Reconnect sau 31 ngày, một hộp quá hạn và một hộp còn hạn. Không dùng được phiếu cũ, không thể hủy khi thiếu bên thứ hai. Phản đối và thử lại có audit, snapshot giữ nguyên. Ca z riêng 1/1, toàn bộ script M08 16/16. Còn M09 và review D35 độc lập.

11.18 · G7, BR-78, AC-72, DEC-02.A4. Thêm điều kiện đọc nguồn cho M09 tại M08, không cấp quyền bình luận. Đối chiếu phiên hiện hành và ACL, Capsule thực sự Opened từng người, đủ quyền nguồn và media, thư Delivered, Surprise Revealed, Moment/Milestone đã chia sẻ. Kiểm tra trước/sau mở, thu quyền, D35. Không tạo tính năng Stage 12. Chưa có M09 runtime, tích hợp end-to-end là BLOCKED_BY_DEPENDENCY.

11.19 (33fbf17cf6dcf53887a021344e45337817500c94) · M08 Independent Reviewer = ACCEPT (0 CRITICAL/HIGH/MEDIUM, 7 LOW M08-LOW-01..07 khong chan P0). REV-0084..0090 = VERIFIED_FIXED. Quality #798 (52432153019, attempt 1, head_sha 33fbf17cf6dcf53887a021344e45337817500c94) PASS ca 3 job (postgres 29m 43s, application 20m 32s, verify 2s, tong 29m 51s). Ghi chu M09: cong nguon app_internal.m08_interaction_source_visible (0405) da verify; runtime comment/reaction M09 thuoc Stage 12 (BLOCKED_BY_DEPENDENCY).
<!-- SECTION:NOTES:END -->

