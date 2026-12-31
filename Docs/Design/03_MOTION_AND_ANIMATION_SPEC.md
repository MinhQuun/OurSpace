# OurSpace — Đặc tả Chuyển động & Hệ thống Animation

## 1. Triết lý chuyển động

Chuyển động trong OurSpace mang tính **biên tập, có xúc giác và có mục đích** (*editorial, tactile, purposeful*):
- Phản hồi nhanh khi người dùng tương tác (hover, nhấn, bật tắt).
- Tạo cảm giác liên tục khi chuyển trang, mở drawer, mở dialog hoặc lọc danh sách.
- Chỉ animate các thuộc tính chạy trên GPU compositor: `transform`, `opacity`, `clip-path`, và chuyển màu nhẹ (`color`, `background-color`, `border-color`, `box-shadow`).
- **Tuyệt đối không** dùng `transition-all`, không animate `width`/`height`/`top`/`left`, không lặp `animate-pulse` vô nghĩa trên nội dung tĩnh.

## 2. Token Timing & Easing

| Token | Giá trị | Ứng dụng |
| --- | --- | --- |
| `--ease-out-expo` | `cubic-bezier(0.22, 1, 0.36, 1)` | Đường cong chủ đạo: entrance, fade-up, drawer, modal, hover lift |
| `--ease-spring` | `cubic-bezier(0.34, 1.56, 0.64, 1)` | Phản hồi xúc giác ngắn: reaction pop, icon nudge, toggle |
| `--ease-in-out` | `cubic-bezier(0.4, 0, 0.2, 1)` | Chuyển màu, trạng thái tab, thanh tiến độ |
| `--dur-fast` | `150ms` | Hover, press scale (`0.98`), focus ring, đổi màu nút |
| `--dur-base` | `240ms` | Tooltip, menu, popover, feedback slide, transition chip |
| `--dur-slow` | `380ms` | Modal, drawer trượt, mở rộng panel, lật trang photobook |
| `--dur-entrance` | `520ms` | Nhịp xuất hiện route mới, stagger danh sách/bento hero |

## 3. Thư viện `@keyframes` toàn cục (`src/app/globals.css`)

| Tên keyframe | Hành vi | Dùng tại |
| --- | --- | --- |
| `os-fade-up` | `opacity: 0 → 1`, `translateY(10px) → 0` | Page transition, hero copy, card stagger, Bento widget |
| `os-fade-in` | `opacity: 0 → 1` | Backdrop modal/drawer, chuyển trạng thái mượt |
| `os-scale-in` | `opacity: 0 → 1`, `scale(0.96) translateY(8px) → 1` | `<dialog>`, modal card, split auth card |
| `os-slide-down` | `opacity: 0 → 1`, `translateY(-8px) → 0` | Thông báo `.form-message`, alert, banner trạng thái |
| `os-slide-left` | `opacity: 0 → 1`, `translateX(100%) → 0` | Slide-over **Command Drawer** (`AppChrome`) |
| `os-shimmer` | Quét ánh sáng nền ấm ngang khung | Skeleton loading state trên Home Dashboard |
| `os-float-gentle` | Dao động dọc rất nhẹ `±4px` (7s ease-in-out) | Polaroid trên Landing (chỉ khi không reduce motion) |
| `os-heart-pop` | `scale(1) → 1.18 → 0.96 → 1` | Reaction pill khi được chọn (`aria-pressed="true"`) |
| `os-bar-grow` | `scaleX(0) → scaleX(1)` (`transform-origin: left`) | Thanh dải màu accent, progress highlight |

## 4. React Motion Primitives (`src/modules/account-platform/features/chrome/`)

| Component | Trách nhiệm | Ghi chú an toàn & A11y |
| --- | --- | --- |
| `ScrollProgressBar` | Đường kẻ tiến trình đọc `2px` màu `--accent` cố định đỉnh viewport (`transform: scaleX(...)`) cập nhật qua passive `scroll` + `requestAnimationFrame`. | `aria-hidden="true"`, không ảnh hưởng layout/overflow, ẩn khi không cuộn được hoặc `reduced-motion`. |
| `PageTransition` | Bọc nội dung route theo `key={pathname}` và chạy `os-fade-up` mượt khi chuyển trang trong App Router. | Không chặn navigation, nội dung luôn ở `opacity: 1` sau khi chạy hoặc khi `reduced-motion`. |
| `MotionReveal` | Quan sát `IntersectionObserver` để kích hoạt hiệu ứng vào khung hình (`fade-up` / `scale-in`) kèm `delay` stagger. | Tự hiện ngay nếu trình duyệt bật `prefers-reduced-motion` hoặc `:root[data-reduced-motion="reduce"]` hoặc không có IO. |
| `TiltCard` | Phối cảnh 3D rất nhẹ (`rotateX/Y ±5deg`) kèm vệt sáng ấm theo con trỏ chuột. | Chỉ chạy trên thiết bị có hover chuột (`@media (hover: hover)`) và không bật `reduced-motion`. |
| `AppChrome` | Render `ScrollProgressBar`, sticky glass top bar (cho các route con `pathname !== "/"` và `pathname !== "/account"`), Command Drawer trượt 10 phân hệ + nút đổi nhanh Light/Dark. | Drawer chỉ mount khi `open === true`, hỗ trợ `Escape`, quản lý focus rõ ràng, không gây xung đột selector E2E. |

## 5. Ánh xạ animation theo từng phân hệ

- **Landing (`/`):** Stagger hero copy (`0ms` → `80ms` → `160ms` → `240ms`), Polaroid `os-scale-in` + `TiltCard` + `os-float-gentle`, mũi tên nút CTA trượt `+3px` khi hover.
- **Home Dashboard (`/`):** Stagger các Bento widget (`40ms` mỗi thẻ, tối đa 6 thẻ), skeleton shimmer khi tải dữ liệu, hover lift `translateY(-2px)` + `--shadow-hover`, dải accent `os-bar-grow`.
- **Account (`/account/*`):** Split auth `os-scale-in`, thông báo `.form-message` `os-slide-down`, hover slide nhẹ trên liên kết directory.
- **M01 Photobooks & Diary:** Lật trang 3D `reader-flip-forward/backward` với `--ease-out-expo` và bóng đổ động; card sách hover nâng gáy + zoom ảnh bìa; entry nhật ký hover trượt nhẹ + fade đọc bài.
- **M02 Media Library:** Hover zoom ảnh mượt `scale(1.035)` trong khung `overflow: hidden`; lightbox `<dialog>` backdrop mờ (`backdrop-filter: blur(8px)`) + `os-scale-in`; progress bar tải lên chuyển động mượt.
- **M03 Food & Places:** Card địa điểm hover lift + stagger, chuyển đổi filter/nav mượt, disclosure `<details>` rõ ràng.
- **M04 Travel Planner:** Modal backdrop mờ + `os-scale-in`, tab pill mượt, stagger card chuyến đi & thống kê.
- **M05 Couple Calendar:** Hover ô lịch mềm, chip sự kiện nâng nhẹ khi hover, chuyển đổi view switch mượt, panel sự kiện & kỷ niệm `os-fade-up`.
- **M06 Bucket List:** Stagger card mục tiêu, hover lift tinh tế, sticky glass feedback bar `os-slide-down`.
- **M07 Budget & Savings:** Custom `<progress>` mượt, card khoản chi/tiết kiệm hover tint nhẹ, stagger danh sách.
- **M08 Special Moments:** Thẻ thư/capsule/surprise `os-fade-up` + hover lift vàng đồng ấm, tab pill mượt.
- **M09 Couple Interaction:** Reaction pill `os-heart-pop` khi bật `aria-pressed="true"`, bình luận mới `os-fade-up`, tab hub mượt.

## 6. Cam kết Reduced Motion (Chuẩn M10 D24)

Cả hai cơ chế dưới đây **bắt buộc** được xử lý đồng bộ trong `src/app/globals.css` và các CSS Module có `@keyframes`:
1. `@media (prefers-reduced-motion: reduce)`
2. `:root[data-reduced-motion="reduce"]`

Khi kích hoạt:
- Mọi animation/transition rút xuống `0.01ms !important`, `animation-iteration-count: 1 !important`, `scroll-behavior: auto !important`.
- Các lớp reveal/entrance **luôn** giữ `opacity: 1 !important; transform: none !important;`.
- `TiltCard` và `ScrollProgressBar` bỏ qua mọi biến đổi/lắng nghe chuyển động trang trí.
- Không bất kỳ thao tác nghiệp vụ nào bị khóa hoặc phụ thuộc vào `animationend`/`transitionend`.
