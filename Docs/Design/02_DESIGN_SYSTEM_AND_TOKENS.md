# OurSpace — Design System & Kiến trúc Token 3 Tầng

Tài liệu định nghĩa hệ thống token thống nhất cho **OurSpace** theo kiến trúc `Primitive → Semantic → Component` nằm tại `src/app/globals.css`. Toàn bộ biến CSS cũ (`--ink`, `--muted`, `--paper`, `--surface`, `--line`, `--line-strong`, `--accent`, `--accent-ink`, `--tint`, `--focus`, `--success-bg`, `--error-bg`, `--error-ink`, `--font-scale`, `--display`, `--gutter`, `--page-title`, `--radius`, `--control-radius`) được **bảo toàn tương thích ngược 100%**.

## 1. Typography (Hỗ trợ đầy đủ tiếng Việt)

Tải qua `next/font/google` tại `src/app/layout.tsx` với `subsets: ["latin", "vietnamese"]` và `display: "swap"`:

| Vai trò | Font family | Biến CSS | Trọng lượng sử dụng | Mục đích |
| --- | --- | --- | --- | --- |
| Display / Editorial Serif | `Playfair Display` | `--font-display` → `--display` | `400`, `500`, `600` (kèm italic) | Tiêu đề trang (`h1`), tiêu đề hero, tiêu đề mục lớn, brand wordmark |
| Body / UI Sans | `Be Vietnam Pro` | `--font-sans` | `400`, `500`, `600`, `700` | Nội dung chính, nút bấm, nhãn form, điều hướng, thẻ dữ liệu |
| Mono / Figures | `JetBrains Mono` | `--font-mono` → `--mono` | `400`, `500` | Số liệu thống kê, đếm ngược, số tiền (`tabular-nums`), mã ngắn, mốc thời gian |

### Thang chữ (Type Scale)
- Mọi kích thước dựa trên `rem` để tự co giãn theo `--font-scale` (từ `100%` tới `200%` trên `320px`).
- `--page-title`: `clamp(2rem, 4vw, 3rem)`, `line-height: 1.15`, `text-wrap: balance`.
- Tiêu đề mục `h2`: `clamp(1.3rem, 2.4vw, 1.75rem)`, `line-height: 1.25`.
- Thân văn bản: `1rem` / `line-height: 1.55`.
- Chữ phụ / metadata: `0.875rem`–`0.9375rem` (`--muted`).
- Số liệu, tiền tệ, ngày giờ trong bảng/thẻ: `font-variant-numeric: tabular-nums`.
- **Quy tắc nhãn:** Ưu tiên sentence case, không lạm dụng uppercase tracking rộng (≥ `0.15em`) hay weight `800`/`900`.

## 2. Bảng màu Semantic (Light & Dark Mode)

### Tầng 2 — Semantic Tokens *(Mặc định: Aqua Editorial)*

> Ghi chú: Từ bản Dynamic Theme (Cách 1), **Aqua** (`#0e7480` sáng / `#52d1dc` tối) là bảng màu mặc định; **Gỗ hồng (Rosewood)** và 6 bảng màu khác (*Rêu rừng*, *Biển đêm*, *Hổ phách*, *Mận chín*, *Đất nung*, *Mực cổ*) được cung cấp qua bộ chọn theme động (`data-palette`).

| Token | Light Mode (`:root` Aqua) | Dark Mode (`:root[data-theme="dark"]` Aqua) | Mục đích |
| --- | --- | --- | --- |
| `--paper` | `#f3f9f9` | `#0e1618` | Nền trang chính |
| `--surface` | `#fbfefe` | `#152124` | Nền thẻ, panel, form, modal |
| `--surface-raised` | `#ffffff` | `#1c2b2f` | Bề mặt nổi nhẹ, card hover, input focus |
| `--surface-subtle` | `#e7f2f2` | `#111b1e` | Nền phụ dịu, header bảng, khung rỗng |
| `--surface-glass` | `rgba(251, 254, 254, 0.85)` | `rgba(18, 29, 32, 0.85)` | Thanh dính trên cùng (`AppChrome`), drawer kính mờ |
| `--ink` | `#162628` | `#eaf6f7` | Chữ chính (tương phản cao) |
| `--muted` | `#4b6569` | `#9ebbc0` | Chữ phụ, mô tả, metadata (đảm bảo ≥ 4.5:1) |
| `--line` | `#d1e3e4` | `#293e43` | Đường kẻ mảnh, viền card mặc định |
| `--hairline` | `rgba(22, 38, 40, 0.08)` | `rgba(234, 246, 247, 0.1)` | Hairline trong suốt tinh tế |
| `--line-strong` | `#87a7ab` | `#67878d` | Viền input, nút phụ, phân tách rõ |
| `--accent` | `#0e7480` | `#52d1dc` | Màu chủ đạo Aqua |
| `--accent-hover` | `#0a5c66` | `#79dfe8` | Trạng thái hover cho CTA chính |
| `--accent-ink` | `#f7fefe` | `#092327` | Chữ trên nền `--accent` (≥ 4.5:1) |
| `--accent-soft` | `rgba(14, 116, 128, 0.1)` | `rgba(82, 209, 220, 0.15)` | Nền highlight mềm, badge nhấn |
| `--tint` | `#dff1f2` | `#19353a` | Nền hover nav, chip nhẹ, khung ảnh chờ |
| `--gold` | `#a07439` | `#e0b97e` | Điểm nhấn thứ cấp (đồng cổ) cho kỷ niệm, capsule |
| `--gold-soft` | `rgba(160, 116, 57, 0.12)` | `rgba(224, 185, 126, 0.15)` | Nền badge kỷ niệm, highlight ấm |
| `--focus` | `#1496a5` | `#7de3ec` | Vòng focus bàn phím (`:focus-visible`) |

### Trạng thái ngữ nghĩa (Status Tokens)

| Token | Light Mode | Dark Mode |
| --- | --- | --- |
| `--success-bg` / `--success-ink` / `--success-border` | `#e7f0e6` / `#22543d` / `#b6d1b3` | `#1d3127` / `#a7e0bf` / `#335946` |
| `--warning-bg` / `--warning-ink` / `--warning-border` | `#fcf3df` / `#7c4a03` / `#e8cb8e` | `#362815` / `#f5cf8a` / `#644920` |
| `--error-bg` / `--error-ink` / `--error-border` | `#f8e5e2` / `#842424` / `#e4bbb5` | `#3e1f22` / `#ffc5c1` / `#6e3439` |
| `--info-bg` / `--info-ink` / `--info-border` | `#e8eef4` / `#234565` / `#b9cce0` | `#1c2936` / `#aecfee` / `#334c66` |

## 3. Khoảng cách (Spacing — Lưới 4px)

| Token | Giá trị | Gợi ý sử dụng |
| --- | --- | --- |
| `--space-1` | `0.25rem` (4px) | Khoảng đệm vi mô bên trong control/badge |
| `--space-2` | `0.5rem` (8px) | Gap giữa icon và nhãn, các nút liền kề |
| `--space-3` | `0.75rem` (12px) | Gap trong nhóm form, padding item danh sách |
| `--space-4` | `1rem` (16px) | Padding panel nhỏ, gap lưới mobile |
| `--space-5` | `1.25rem` (20px) | Padding card tiêu chuẩn |
| `--space-6` | `1.5rem` (24px) | Padding card lớn, khoảng cách nhóm |
| `--space-8` | `2rem` (32px) | Khoảng cách giữa các section |
| `--space-12` | `3rem` (48px) | Nhịp dọc lớn giữa các khối trang |
| `--gutter` | `clamp(1rem, 4vw, 3rem)` | Lề ngang co giãn toàn app |

## 4. Bo góc lồng nhau (Nested Border Radii)

Quy tắc: `radius_con = radius_cha - padding` (không nhỏ hơn `4px`).

| Token | Giá trị | Đối tượng |
| --- | --- | --- |
| `--radius-xs` | `0.375rem` (6px) | Tag nhỏ, keycap, vạch trạng thái |
| `--control-radius` | `0.5rem` (8px) | Input, select, button, nav item |
| `--radius` | `0.875rem` (14px) | Card tiêu chuẩn |
| `--radius-lg` | `1.25rem` (20px) | Modal, panel hero, split auth |
| `--radius-pill` | `9999px` | Pill badge, reaction chip, progress track |

## 5. Độ nổi & Bóng đổ (Elevation)

- **Light mode:** Bóng đổ ấm theo sắc nâu espresso (`rgba(44, 33, 32, ...)`) đa tầng, tự nhiên như giấy đặt trên bàn.
- **Dark mode:** Ưu tiên chênh lệch độ sáng bề mặt (`--paper` → `--surface` → `--surface-raised`) kết hợp hairline `--inset-highlight` và bóng sâu mềm.
- Các mức token: `--shadow-xs`, `--shadow-sm`, `--shadow-md`, `--shadow-lg`, `--shadow-hover`, `--shadow-modal`, `--inset-highlight`.

## 6. Hệ thống Icon SVG (`OsIcon`)

- Tệp dùng chung: `src/modules/account-platform/features/chrome/icons.tsx`.
- Không dùng emoji làm icon điều hướng hay trạng thái cấu trúc.
- Chuẩn vẽ: `viewBox="0 0 24 24"`, `fill="none"`, `stroke="currentColor"`, `strokeWidth="1.65"`, `strokeLinecap="round"`, `strokeLinejoin="round"`, luôn kèm `aria-hidden="true"` khi đứng cạnh nhãn chữ.
- Kích thước mặc định: `18px`–`20px` đồng nhất; box icon cố định để nhãn căn thẳng hàng.

## 7. Tiêu chuẩn Accessibility & Chống tràn ngang

- Vùng chạm tối thiểu `min-height: 44px` cho mọi button, link điều hướng và control tương tác.
- Mọi nút chỉ có icon đều bắt buộc có `aria-label` rõ nghĩa.
- Không để `document.documentElement.scrollWidth > clientWidth` kể cả khi viewport `320px` và `font-scale: 2.00` (`32px`):
  - Dùng `overflow-x: clip` trên vỏ trang/animation wrapper.
  - Mọi cột grid dùng `minmax(0, 1fr)` và `min-width: 0` trên phần tử con.
  - Dùng `flex-wrap: wrap` cho thanh công cụ, nav và tab.
