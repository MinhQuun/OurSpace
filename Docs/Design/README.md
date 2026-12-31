[OurSpace](../../README.md) / [Tài liệu](../README.md) / Thiết kế

# Thiết kế giao diện OurSpace

Định hướng giao diện, token và chuyển động. Tra phần triển khai theo phân hệ
trong [bản đồ mã nguồn M01–M10](../../src/README.md).

[Tài liệu thiết kế](#chọn-tài-liệu-theo-việc-cần-làm) ·
[Mã giao diện](#điểm-bắt-đầu-trong-mã) · [Kiểm tra khi sửa UI](#kiểm-tra-khi-sửa-giao-diện)

## Chọn tài liệu theo việc cần làm

| Tài liệu | Dùng khi cần |
| --- | --- |
| [Rà soát UI/UX và định hướng](01_UI_UX_AUDIT_AND_DIRECTION.md) | Tra vấn đề theo route. Báo cáo ghi nhận 40 file CSS và 10 phân hệ ngày 31/12/2026, gồm dark mode, typography, chuyển động và phản hồi tương tác. |
| [Design system và token](02_DESIGN_SYSTEM_AND_TOKENS.md) | Chọn màu, chữ, khoảng cách và kiểm tra tương phản. Tài liệu mô tả ba tầng token, bảng màu sáng và tối, font tiếng Việt, lưới 4px, bo góc, elevation và icon. |
| [Đặc tả chuyển động](03_MOTION_AND_ANIMATION_SPEC.md) | Chọn hiệu ứng hoặc kiểm tra reduced motion theo M10 D24. Tra easing, duration, keyframes và React primitives. |
| [Đề xuất đồng bộ theme qua máy chủ](04_DYNAMIC_THEME_SERVER_SYNC_PROPOSAL.md) | So sánh `localStorage` với PostgreSQL và xem cách xử lý nháy theme khi SSR, xung đột tùy chọn cá nhân, cặp đôi và preset. |

## Điểm bắt đầu trong mã

- Reset toàn ứng dụng và token chung nằm trong [`globals.css`](../../src/app/globals.css).
  Các CSS Module nằm cạnh UI phụ trách tính năng.
- [`AppChrome`](../../src/modules/account-platform/features/chrome/app-chrome.tsx)
  chứa vỏ ứng dụng và điều hướng. Các
  [motion primitives](../../src/modules/account-platform/features/chrome/motion-primitives.tsx)
  và [theme engine](../../src/modules/account-platform/features/chrome/theme-engine.ts)
  nằm cùng nhóm.

## Kiểm tra khi sửa giao diện

- **Điều hướng và selector.** Giữ các URL và selector mà E2E sử dụng, như `aria-label`, `data-widget`,
  `.home-widget-list > article` và thông báo `role="status"` của bản thử nghiệm.
  Drawer điều hướng chỉ mount khi mở để mỗi liên kết có một mục tiêu Playwright.
- **Chủ đề và bố cục.** Thử giao diện sáng, tối, mobile rộng `320px` và
  `font-scale: 2.00`. Dùng biến CSS ngữ nghĩa cho màu.
- **Chuyển động.** Kiểm tra nội dung vẫn hiển thị khi giảm chuyển động qua
  `prefers-reduced-motion` hoặc `data-reduced-motion="reduce"`. Ưu tiên CSS và
  React primitives sẵn có.
- **Kiểm thử.** Dùng
  [bộ E2E đúng với tính năng](../../e2e/README.md) để kiểm tra điều hướng, bố cục
  và thao tác trên desktop và mobile.
