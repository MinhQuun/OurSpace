---
id: OS-8QBXSX
title: Rà soát README của OurSpace
status: done
priority: medium
labels:
  - documentation
createdAt: '2026-12-31T09:17:30.854Z'
updatedAt: '2026-12-31T09:31:44.033Z'
completedAt: '2026-12-31T09:25:30.646Z'
timeSpent: 420
---
# Rà soát README của OurSpace

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Rà toàn repo và cập nhật README phục vụ onboarding, phát triển, kiểm thử và vận hành. Kế hoạch đã duyệt: https://chatgpt.com/space/page_dc0be9f464d88191813e639b22803082
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 README gốc chỉ đường chạy local, kiểm thử và vận hành.
- [x] #2 Một bản đồ M01–M10, README riêng dành cho quy trình đặc thù.
- [x] #3 README hiện hành được cập nhật theo repo, baseline lưu trữ giữ nguyên.
- [x] #4 Liên kết nội bộ và tên lệnh được kiểm tra, ví dụ luồng module có thể lần theo.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Kiểm kê thư mục và đối chiếu tài liệu với mã/cấu hình. 2. Thêm README gốc, bản đồ M01–M10 và README hỗ trợ ở nơi cần. 3. Cập nhật các README đang dùng. 4. Kiểm tra liên kết, lệnh, luồng tra cứu module và diff.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Thêm 7 README (gốc, src, scripts, e2e, integration, M01, M02), cập nhật 4 README đang dùng (Docs, Design, db, fixture HEIC). Kho nguồn được chỉ định chỉ đọc. Đã kiểm 244 liên kết/anchor nội bộ, 54 tham chiếu lệnh, đủ 10 module và các mục SQL, đúng checksum HEIC, diff whitespace sạch. test:requirements 27/27, unit test ảnh M02 18/18. Playwright xác nhận chọn đúng ca HEIC HTTP và UI bằng --list. Chạy smoke với Chromium sẵn có, Playwright báo từng ca đạt 10/10 nhưng tiến trình giữ phiên sau ca cuối.

Tinh chỉnh bố cục 11 README theo yêu cầu tiếp theo: minh họa có sẵn ở README gốc, đường dẫn quay lại và liên kết chuyển mục, bảng module gọn, khung ghi chú, hướng dẫn migration cũ có thể mở rộng. So sánh với bản trước xác nhận giữ đủ liên kết và lệnh cũ, kiểm tra 286 liên kết nội bộ và 54 tham chiếu lệnh. Render kiểm tra cả 11 tài liệu ở 390px và 1280px bằng Chromium. Baseline lưu trữ vẫn theo phạm vi chỉ đọc.
<!-- SECTION:NOTES:END -->

