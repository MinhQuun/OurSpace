---
id: OS-XHCP6N
title: Làm rõ tên route API động trong App Router
status: done
priority: high
labels:
  - api
  - architecture
  - readability
createdAt: '2026-12-04T01:49:58.054Z'
updatedAt: '2026-12-04T01:59:43.565Z'
completedAt: '2026-12-04T01:59:43.565Z'
timeSpent: 0
---
# Làm rõ tên route API động trong App Router

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Review các thư mục src/app/api dùng [action] và tham số bracket để cải thiện khả năng đọc trong Explorer. Ưu tiên tách [action] thành route tên nghiệp vụ cụ thể nhưng giữ nguyên URL và HTTP semantics; bảo toàn dynamic resource parameters nếu cần cho REST.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Đọc Next.js 16.4.6 route/dynamic-segment docs và kiểm kê API route hiện có. 2. Tìm danh sách action, callers và HTTP methods cho từng [action] route. 3. Chọn thay đổi không làm đổi URL contract; tách action endpoints thành folder tĩnh nếu có thể, giữ [id] resource parameters nếu cần. 4. Cập nhật hướng dẫn source structure/code rules nếu cần. 5. Chạy static checks và kiểm tra route map; không chạy test suite nếu người dùng chưa yêu cầu.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Đã thay 9 route [action] bằng 62 route tĩnh với URL và GET/POST handler hiện có được giữ nguyên; chuyển logic gốc vào 9 thư mục private _handlers. Giữ [mediaId], [bookId], [pageId], [jobId], [variantId] vì đây là tham số tài nguyên của URL. Cập nhật Docs/05_OURSPACE_CODE_RULES.md, Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md và Docs/03_OURSPACE_BUILD_REPORT.md. Lint, typecheck và git diff --check đạt; không chạy test suite. Typecheck được chạy lại sau khi xóa cache .next/dev/types/validator.ts bị stale.
<!-- SECTION:NOTES:END -->

