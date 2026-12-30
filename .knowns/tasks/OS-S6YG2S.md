---
id: OS-S6YG2S
title: Stage04.146 — Hoàn thiện kiểm tra quyền, tìm kiếm và cảnh báo liên kết Media Library
status: done
priority: medium
labels:
  - stage04
  - m02
createdAt: '2026-12-29T23:59:20.167Z'
updatedAt: '2026-12-30T02:17:01.161Z'
completedAt: '2026-12-30T02:17:01.161Z'
timeSpent: 0
---
# Stage04.146 — Hoàn thiện kiểm tra quyền, tìm kiếm và cảnh báo liên kết Media Library

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Review product_review trên 8f47d8af. Bổ sung các khoảng thiếu của D10, ML11, AC03/08/29/36/48/52/61. Kiểm bằng UI desktop/mobile và PostgreSQL thật trên môi trường thử cô lập.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A/B, deny và phân trang truy vấn Gallery theo tên, ngày, liên kết và quyền hiện tại.
- [x] #2 Kiểm chứng batch 20 file, giới hạn cấu hình, drag-drop, cảnh báo trước Trash, Viewer bỏ qua quyền đã thu hồi.
- [x] #3 Xác minh khôi phục album, tags, variant, usage, original, Trash và revoke trong drill cô lập.
- [x] #4 Chặn trộn canDownload của Space đã đóng và quyền Viewer hiện tại cho download và export. Không lộ Draft cho người chỉ đọc Published. Kiểm tra liên kết album và cảnh báo khi Restore.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Kiểm tra quyền thời điểm truy vấn và trước Trash, bổ sung lọc chia sẻ, tìm liên kết, thông báo lỗi dung lượng, loại metadata khỏi video MP4 và kiểm thử queue 20 file, desktop/mobile. Bổ sung kiểm chứng §13.3 trên drill phục hồi Photobook bằng fixture M02 riêng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
product_review phát hiện HIGH khi kiểm tra lại ACL trên working tree. Khóa sắp xếp khi có bộ lọc chia sẻ. Thu hẹp truy vấn tên sách và liên kết theo nguồn M01 hiện hành. Kiểm tra riêng khi ghép lại sau Disconnect.

04.146 · Migration 0425–0429. 423 unit, 21 requirements, 15+9+5 PostgreSQL theo delta, 7 Storage, 4 artifact, 2 race, 61 HTTP/desktop/mobile và 4 kiểm tra lại sau 0429. Drill restore 203 bảng và 10 object, 2/2 UI, kiểm B không đọc được nguồn sau revoke, C1 giữ nguyên sau C2. Đã bổ sung ca quyền Editor cũ của Book và ảnh tại Space closed, viewer mới không thấy Draft hoặc quyền tải. Chờ Quality và review trên commit.

Quality #809 đạt 9/9 trên 8f6c558bfcc90d8005e16dae2e459a2737ad4154. Review CHANGES_REQUIRED bổ sung M02-REV-01..06. 04.147 dùng 0430 để kiểm grant hiện hành khi nhiều Space và cảnh báo phụ thuộc, MP4 HTTP 415 sau ACL, giới hạn upload, cursor NUL và đọc lại hash khi restore. product_review kiểm working tree chưa thấy blocker. Phát hiện fixture PostgreSQL gọi trash_calendar_event thiếu loại event, đã sửa và chạy lại PASS 1/1 trong 16,586s. Storage 7/7 trên ourspace_m02147c qua 0430. Chờ re-review độc lập trên SHA mới.

04.148 · Nghiệm thu implementation M02 trên 6d67fe34ed31efb4d74e4f8399be08deb45d7413. product_review ACCEPT cả 6 điểm M02-REV-01…06, DoD, 8 P0, 66 AC, 13 ML, A/B desktop/mobile và recovery. Chạy lại 1 + 17 PostgreSQL, 63 Playwright M02, 7 Storage, 4 artifact, 2 race, 2 recovery. Đã điều chỉnh AC55 trong audit. Quality #810 attempt 1 đạt 9/9, 275/275 PostgreSQL, 426 unit, 21 requirements. https://github.com/MinhQuun/OurSpace/actions/runs/52659498702 . Theo PO ngày 30/12/2026, phần production EXTERNAL_BLOCKED thuộc OS-4G1B04, OS-X1B120, OS-VA3EQ0, OS-0JGV3C và OS-WHNT83. Chặn bật export đến khi xác minh đủ cả năm. Xem Docs/BuildReports/Stage-04-Media-Library.md.
<!-- SECTION:NOTES:END -->

