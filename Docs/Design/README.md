# OurSpace — Design System, UI/UX & Motion Hub

Thư mục này tập trung toàn bộ tài liệu thiết kế giao diện, hệ thống token, định hướng sáng tạo và kiến trúc animation cho **OurSpace** — không gian riêng tư 10 phân hệ (`M01`–`M10`) của hai người.

## Danh mục tài liệu

1. **[01_UI_UX_AUDIT_AND_DIRECTION.md](01_UI_UX_AUDIT_AND_DIRECTION.md)**
   - Tổng hợp nguyên tắc từ 7 skill UI/UX & Animation (`ui-ux-pro-max`, `unslop`, `ui-styling`, `design-system`, `design`, `brand`, `cinematic-scroll-websites`).
   - Báo cáo rà soát toàn bộ **40 file CSS** và **10 phân hệ nghiệp vụ**.
   - Danh sách lỗi cụ thể: hardcoded màu phá dark mode, thiếu token chung, typography rời rạc, thiếu chuyển động & phản hồi tương tác.
   - Định hướng sáng tạo 5 dòng và bảng chuyển đổi chi tiết từng route trong `src/app/`.
2. **[02_DESIGN_SYSTEM_AND_TOKENS.md](02_DESIGN_SYSTEM_AND_TOKENS.md)**
   - Kiến trúc token 3 tầng: Primitive → Semantic → Component.
   - Bảng màu **Warm Cream Editorial** (Light) & **Rich Espresso** (Dark) với độ tương phản WCAG ≥ 4.5:1.
   - Bộ font hỗ trợ tiếng Việt đầy đủ: `Playfair Display` + `Be Vietnam Pro` + `JetBrains Mono`.
   - Quy chuẩn spacing (lưới 4px), nested border radius, shadow/elevation, glass surface, icon SVG và kiểm soát tràn màn hình (`320px` @ `font-scale: 2.00`).
3. **[03_MOTION_AND_ANIMATION_SPEC.md](03_MOTION_AND_ANIMATION_SPEC.md)**
   - Triết lý motion biên tập (tactile, GPU-composited, không nhấp nháy vô nghĩa).
   - Hệ thống easing (`--ease-out-expo`, `--ease-spring`, `--ease-in-out`) và duration tokens.
   - Danh mục `@keyframes`, React motion primitives (`AppChrome`, `ScrollProgressBar`, `PageTransition`, `MotionReveal`, `TiltCard`).
   - Ánh xạ hiệu ứng cho từng phân hệ và cam kết tôn trọng `prefers-reduced-motion` + M10 D24 (`:root[data-reduced-motion="reduce"]`).
4. **[04_DYNAMIC_THEME_SERVER_SYNC_PROPOSAL.md](04_DYNAMIC_THEME_SERVER_SYNC_PROPOSAL.md)**
   - Phân tích UI/UX cần cải thiện khi nâng cấp Dynamic Theme từ `localStorage` (Cách 1) lên đồng bộ PostgreSQL đa thiết bị (Cách 2): chống FOUC SSR, ưu tiên màu cá nhân/cặp đôi, OKLCH, conflict UX, adaptive SVG artwork, View Transitions API và Mood Presets.

## Nguyên tắc bất biến khi triển khai UI

- **Không phá E2E / Selector:** Giữ nguyên URL, text nhãn/nút, `aria-label`, `data-widget`, `.home-widget-list > article`, `role="status"` (`"Bản thử nghiệm"`).
- **Không trùng link điều hướng:** Drawer điều hướng 10 phân hệ ở `AppChrome` chỉ mount khi mở, tránh xung đột strict-mode trong Playwright.
- **Không tràn ngang ở mọi kích thước:** Bao gồm cả mobile `320px` với `font-scale: 2.00` (`32px`).
- **Tôn trọng Dark Mode & Reduced Motion:** 100% màu dùng CSS variable ngữ nghĩa; không ẩn nội dung ở `opacity: 0` khi tắt chuyển động.
- **Không thêm dependency nặng không cần thiết:** Sử dụng CSS GPU-composited + React primitives nội bộ và `next/font/google` để giữ bundle gọn và sạch `npm audit`.
