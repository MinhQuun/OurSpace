---
id: OS-EHVEW9
title: Tạo và kiểm chứng hai tài khoản demo đăng nhập được trên localhost
status: done
priority: medium
labels: []
createdAt: '2026-12-31T07:17:03.562Z'
updatedAt: '2026-12-31T07:59:20.041Z'
completedAt: '2026-12-31T07:59:20.041Z'
timeSpent: 0
---
# Tạo và kiểm chứng hai tài khoản demo đăng nhập được trên localhost

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Dùng signup, Mailpit và luồng ghép đôi cục bộ, giữ quyền bình đẳng M10 D06. Kiểm tra login và dashboard thật cho cả hai tài khoản. Không lưu mật khẩu trong Git.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Kiểm tra seed và vai trò theo D06. Đăng ký hai tài khoản local, xác minh Mailpit, thử đăng nhập UI và ghép đôi trong 2 phiên, xác nhận dashboard thật rồi đăng xuất.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Hai tài khoản local xác minh qua Mailpit, đăng nhập UI 200 ở hai trình duyệt, ghép đôi và xác nhận thành công. Dashboard mỗi bên trả 200 active và 5 widget. Thông tin đăng nhập chỉ lưu trong .local ngoài Git. Không thêm đặc quyền.

Bổ sung đăng nhập bằng hai bí danh HUIT ở máy phát triển, giữ nguyên kiểm tra mật khẩu Supabase và cặp hồ sơ hiện có. Kiểm tra trên UI và tắt tính năng khi chạy production.

Hai bí danh local được kiểm tra bằng biểu mẫu thật, login/dashboard/logout 200, Space active. localDemoEnabled giới hạn ở development và loopback, xác thực GoTrue như cũ. Giữ .env.local và thông tin thử ngoài Git. 10 unit test, ESLint và tsc đều đạt.

Bổ sung thiết lập trên máy mới sau khi pull. Dùng Docker local, tạo khóa riêng, đăng ký và kiểm tra qua Mailpit, giữ dữ liệu từng máy độc lập. Kiểm thử và đưa hướng dẫn vào Git.

scripts/setup_demo.py và Docs/LOCAL_DEMO.md hỗ trợ máy mới. Đã chạy hai lần với cụm Docker tạm tách biệt, kiểm tra hai tài khoản được xác minh, mật khẩu giữ nguyên, đối chiếu Node.js và đăng nhập GoTrue cả hai thành công. Từ chối ghi đè cấu hình sẵn có. Dữ liệu và ghép đôi vẫn riêng theo máy.
<!-- SECTION:NOTES:END -->

