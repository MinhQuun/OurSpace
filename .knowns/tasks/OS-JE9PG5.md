---
id: OS-JE9PG5
title: Stage11.08 — M08 Lịch sử, thùng rác, xuất và phục hồi
status: done
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:32.552Z'
updatedAt: '2026-12-29T02:55:39.253Z'
completedAt: '2026-12-29T02:55:39.253Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.08 — M08 Lịch sử, thùng rác, xuất và phục hồi

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-08 · AC-M08-78–83 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Audit an toàn, Trash ≥30 ngày, quyền khi tạo và giao export. QA 16
- [x] #2 Backup/restore bảo toàn snapshot và trạng thái, DEC-01, OP-01/02. QA 15,19
- [x] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Audit an toàn, Trash ≥30 ngày, quyền khi tạo và giao export. QA 16. Backup/restore bảo toàn snapshot và trạng thái, DEC-01, OP-01/02. QA 15,19. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.01 · 0374 và 0378. test_d PASS với revoke sau export và idempotent Restore. Còn recovery drill, quyền và trạng thái từng người, OP-01/02. Chi tiết trong Docs/BuildReports/Stage-11-Special-Moments.md. Chờ review độc lập.

11.13 · G8, AC-78,82, UC-21, QA-16. Kiểm lại quyền từng nguồn trước khi giao bản xuất, chỉ xuất hộp đã mở và còn quyền. Tải JSON bằng yêu cầu mới, không tái sử dụng nội dung preview. Kiểm tra tiêu đề, URL và thông tin tệp của hộp Secret, quyền bị thu hồi giữa lúc tạo và giao, giữ lịch sử đã che nội dung. Sau đó xử lý Trash và bài thử sao lưu, phục hồi.

11.13 · 0401, m08_export_view/index/read_export, m08_personal_history và ExportActions. JSON không xuất hộp chưa mở, không có tệp gốc và không thể tải lại bản cũ sau thu quyền ảnh. H, d, snapshot và W đạt. 16/16 DB, Reveal 4/4, E2E desktop/mobile 10/10. Phát hiện REV-0090 qua M10, restored nhưng nguồn còn deleted_at và có thể purge trong hạn. 11.14 · G8 AC-79–81, UC-20, QA-20. Kiểm tra M10 Trash trực tiếp, đồng bộ trạng thái M08 với quyền nguồn, không cho purge trước 30 ngày, phục hồi sau giờ hẹn không tái mở hộp đã hủy. Thử mất phản hồi Restore, dùng lại cùng lệnh. Không thay đổi chính sách xóa mọi bản sao.

11.14 · REV-0090, 0402, test_i_center và recovery.spec.ts. Sau khi sửa, Restore qua M10 bỏ deleted_at, purge sớm bị chặn, hai phiên Restore đồng thời chỉ khôi phục một lần, không cấp lại grant. Kiểm tra đủ 720 giờ, hết hạn, hộp đã hủy giữ nguyên niêm phong khi phục hồi sau hạn. E2E 12/12 desktop/mobile có mất phản hồi và thử lại cùng command, PostgreSQL 17/17, Reveal 4/4, M02 M05 M07 4/4. 11.15 · G8, AC-81,83,85, QA-15,20. Tách khôi phục mục đang giữ trong Thùng rác khỏi phục hồi hệ thống. Ràng buộc bản sao lưu với phạm vi và trạng thái gốc, không sao thêm plaintext Secret, không khôi phục grant hay lịch cũ. Báo số mục được khôi phục, thử phát lại và mất mạng. Sau đó diễn tập phục hồi PostgreSQL và Storage trên hai DB mới.

11.15 · 0403. Kiểm chứng điểm khôi phục cá nhân, chia sẻ, hết hạn, v1, chống lặp và giữ Seal. Ca d và K, Reveal 4/4, W và I2 trong 12/12 Playwright M08, M05 4/4. Không dùng kết quả này để kết luận phục hồi sau mất toàn bộ hệ thống. 11.16 · G8, AC-83, QA-15 và §11.2. Tái sử dụng phần cô lập và kiểm chứng của diễn tập M01. Tạo cặp DB nguồn/đích và bucket private mới mỗi lượt, lưu gói mã hóa trong bộ nhớ. Thử mất DB và tệp, gói lỗi, phục hồi, so sánh mọi bảng và byte, kiểm tra khóa, từng recipient, hủy, D35, revoked, Letter và worker. Thêm vào Quality, kiểm tra lại M01.

11.16 · R, test:m08:recovery đạt 183 bảng, 404 migration, 2 tệp, 7 Capsule, 3 thư (6,336 s). Dùng DB và Storage riêng, thử hỏng gói, mất nguồn, phát lại, xác nhận hash, ACL và trạng thái từng người sau phục hồi. M01 2/2, gói 5/5. Còn #2 do QA-19, OP-01/02 và review. 11.17 · G8, G6. AC-70,81 và QA-19, DEC-01.A2–5. Tách yêu cầu xóa dữ liệu cá nhân khỏi hủy Capsule chung, nhận và theo dõi yêu cầu của chính chủ hoặc người góp phần. Không trao cho ứng dụng quyền phê duyệt hay xóa. Kiểm tra quyền M02 khi tệp vào Thùng rác và khôi phục, kiểm tra ACL, snapshot, file và export trước/sau thu hồi. OP-01/02 tiếp tục chờ PO.

11.17 · X, J, snapshot đạt trên desktop/mobile (12/12). Chỉ ghi nhận yêu cầu cá nhân và cho chủ yêu cầu xem tiến độ, không cấp quyền quyết định cho runtime. Người được chia sẻ ảnh không thể yêu cầu thay chủ ảnh. Thu quyền khi ảnh trong Thùng rác rồi Restore không làm lộ byte hay đưa ảnh trở lại bản xuất. #2 vẫn chờ OP-01, OP-02. Thử phục hồi mới 184 bảng, 405 migration đạt.

11.19 (33fbf17cf6dcf53887a021344e45337817500c94) · M08 Independent Reviewer = ACCEPT (0 CRITICAL/HIGH/MEDIUM, 7 LOW M08-LOW-01..07 khong chan P0). REV-0084..0090 = VERIFIED_FIXED. Quality #798 (52432153019, attempt 1, head_sha 33fbf17cf6dcf53887a021344e45337817500c94) PASS ca 3 job (postgres 29m 43s, application 20m 32s, verify 2s, tong 29m 51s). Ghi chu OP-01/OP-02: POLICY_BLOCKED cho retention/purge moi ban sao/backup va ngoai le huy hop chung; 0404 da tach rieng yeu cau xoa ca nhan.
<!-- SECTION:NOTES:END -->

