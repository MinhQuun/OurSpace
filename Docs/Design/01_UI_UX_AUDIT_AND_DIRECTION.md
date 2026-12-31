# OurSpace — Báo cáo Rà soát UI/UX & Định hướng Thiết kế Toàn diện

**Phạm vi rà soát:** Toàn bộ `src/app/` và `src/modules/` (**40 file CSS**, **10 phân hệ M01–M10**, Landing, Home Dashboard, Account Suite).  
**Cập nhật:** 31/12/2026.

## 1. Tổng hợp nguyên tắc từ các skill UI/UX & Animation

| Skill | Nguyên tắc cốt lõi áp dụng cho OurSpace |
| --- | --- |
| `ui-ux-pro-max` | Typography editorial (`Playfair Display` + sans dễ đọc tiếng Việt), phân cấp rõ bằng khoảng thở & tỷ lệ, hiệu ứng page transition/stagger mượt, checklist WCAG 4.5:1 & focus-visible rõ ràng. |
| `unslop` | Giữ chất riêng của sản phẩm — tránh gradient tím/xanh AI slop, tránh emoji làm icon điều hướng, tránh `transition-all` và `animate-pulse` vô nghĩa; tập trung "một vài điểm sáng" (Polaroid hero, photobook flip, Bento summary) trên nền chrome tinh tế, yên tĩnh. |
| `ui-styling` | Component có thể kết hợp linh hoạt, ưu tiên mobile-first, accessible primitives (ARIA, focus trap/Escape trên drawer & dialog), quản lý dark mode nhất quán qua biến CSS. |
| `design-system` | Kiến trúc token 3 tầng (Primitive → Semantic → Component), tuyệt đối không hardcode mã hex rời rạc trong CSS module của feature. |
| `design` | Đồng bộ nhận diện icon SVG nét mảnh thống nhất (1.65px stroke, bo tròn), bố cục hài hòa, ưu tiên chất liệu ảnh/giấy thật. |
| `brand` | Giọng điệu ấm áp, riêng tư, tinh tế bằng tiếng Việt tự nhiên ("Chuyện của chúng mình", "Không gian riêng của hai người"), không cường điệu hóa marketing. |
| `cinematic-scroll-websites` | Thanh tiến trình đọc (`ScrollProgressBar`), stagger entrance có kiểm soát, chiều sâu phối cảnh nhẹ (`TiltCard` trên ảnh Polaroid) và scroll reveal tôn trọng `reduced-motion`. |

> *Ghi chú credit: Các nguyên tắc chống giao diện mẫu "AI slop" tham khảo từ skill `unslop` bởi Damir Sokolovsky ([@heydamir](https://x.com/heydamir)), CC BY 4.0.*

## 2. Định hướng sáng tạo (Creative Direction — 5 dòng)

- **Product:** Không gian riêng tư trọn vẹn cho hai người lưu giữ ảnh, sách ảnh, nhật ký, lịch chung, địa điểm hẹn hò, chuyến đi, ước muốn, ngân sách và khoảnh khắc bất ngờ.
- **Character:** Ấm áp, biên tập, có xúc giác và sống động (*warm, editorial, tactile, alive*).
- **World:** Giấy kem ngà (`#f9f5ee`) & espresso sâu dịu mắt ở dark mode (`#141111`), sắc gỗ hồng/đỏ rượu vang (`#892e40` sáng / `#f2a2b0` tối), điểm nhấn đồng cổ (`#b07d44` sáng / `#dfb37a` tối), đường kẻ hairline mảnh và bóng đổ đa tầng tự nhiên.
- **Moments:**
  1. Trang Landing với ảnh Polaroid `lake.svg` nghiêng nhẹ phản hồi 3D (`TiltCard`), ánh sáng nền ấm dịu và chuỗi xuất hiện có nhịp điệu.
  2. Lớp vỏ điều hướng `AppChrome` kính mờ dính đỉnh trang kèm thanh tiến trình đọc, Command Drawer mở trượt mượt cho 10 phân hệ và Home Dashboard bố cục Bento giàu chiều sâu.
  3. Trải nghiệm xúc giác riêng từng module: bìa sách & lật trang 3D ở Photobook, gallery zoom mượt & lightbox mờ nền ở Media Library, giấy đọc báo/tạp chí ở Diary, pill sự kiện & lịch phân khúc ở Calendar, thanh tiến độ mượt ở Budget/Bucket, phản hồi nảy nhẹ ở Interaction.
- **Signature:** Đường hairline mảnh kèm vạch/chấm nhấn rosewood xuất hiện nhất quán trên trạng thái active điều hướng, rail dòng thời gian, ô "hôm nay" trên lịch và điểm nhấn đầu thẻ.

## 3. Kết quả quét toàn bộ 40 file CSS & Lỗi hiện trạng

### 3.1. Vấn đề toàn cục (Global & Typography)
- **Font hệ thống thô:** `src/app/globals.css` dùng `"Times New Roman", Times, serif` và `"Segoe UI", system-ui, sans-serif`, chưa tải webfont tối ưu cho tiếng Việt (`Playfair Display`, `Be Vietnam Pro`, `JetBrains Mono`).
- **Thiếu tầng token & bóng đổ:** Không có biến `--shadow-*`, `--surface-raised`, `--surface-glass`, `--gold`, `--warning-*`, `--info-*`, `--ease-*`, `--dur-*`. Giao diện phẳng hoàn toàn, thiếu chiều sâu.
- **Thiếu lớp vỏ điều hướng chung (App Chrome):** Các trang con (`/media`, `/photobooks`, `/diary`, `/calendar`, `/places`, `/trips`, `/bucket-list`, `/budget-savings`, `/special-moments`, `/interactions`) chỉ có mỗi link chữ thô `← Trang chủ`, khiến người dùng phải quay về trang chủ liên tục.
- **Hover thô cứng:** `account-card button:hover` dùng `box-shadow: inset 0 0 0 2px currentColor;` tạo viền dày gắt; không có hiệu ứng nhấn (`:active scale`) hay chuyển trạng thái mượt.
- **Thiếu animation framework nội bộ:** Toàn app chỉ có duy nhất hiệu ứng lật trang ở `page-canvas.module.css` và `transition: 150ms` trên màu nền; không có page transition, scroll reveal, shimmer skeleton, progress bar hay dialog backdrop blur.

### 3.2. Lỗi Dark Mode & Hardcode màu (Phát hiện cụ thể theo file)
| File CSS | Lỗi phát hiện | Mức độ |
| --- | --- | --- |
| `src/modules/photobooks/features/diary/diary-reader.module.css` | Hardcode nền sáng & chữ tối (`#fff`, `#fffdf9`, `#352b29`, `#392e2c`, `#dacac7`, `#eaded6`, `color: white`) gây chói/mù chữ khi bật Dark Mode. | Nghiêm trọng |
| `src/modules/couple-calendar/features/event-detail/event-detail.module.css` | Gần như toàn bộ màu bị hardcode light mode (`#282522`, `#fffdfb`, `#735340`, `#f7f2ed`, `#8a6045`, `white`, `#4c463f`). | Nghiêm trọng |
| `src/modules/media-library/features/media/storage/storage.module.css` | Hardcode `#b9b9b9`, `#f4f4f4`, `#505050` làm hỏng tương phản Dark Mode. | Cao |
| `src/modules/media-library/features/media/viewer/viewer.module.css` | Hardcode `#888` và `<dialog>` thiếu nền/chữ token + backdrop chưa có blur/animation. | Cao |
| `src/modules/couple-interaction/features/panel/interaction-panel.module.css` | Dùng biến không tồn tại `--border` (fallback `#d8d4cf`), hardcode `#fff`, `#912018`, `#fef3f2`. | Cao |
| `src/modules/travel-planner/travel.module.css` | `.badgeWarn` (`#fef3c7` / `#92400e`) và `.badgeOk` (`#dcfce7` / `#166534`) hardcode light mode; modal thiếu hiệu ứng & backdrop blur. | Trung bình |
| `src/modules/couple-calendar/features/event-detail/event-diary-references.module.css` | Dùng `var(--border)` không được định nghĩa trong `globals.css` (nên dùng `var(--line)`). | Trung bình |
| `src/modules/couple-calendar/features/event-detail/event-media.module.css` | Dùng `var(--border, #d8d8df)` không khớp token `--line`. | Trung bình |
| `src/modules/special-moments/features/workspace/workspace.module.css` | Chứa shim `:global(.flex)`, `:global(.grid)`, `:global(.bg-rose-800)` rời rạc thay vì thiết kế card/tab đồng nhất. | Trung bình |
| `src/modules/bucket-list/workspace.module.css` | Dùng `border-top: 4px solid var(--accent)` thô và shadow cứng `#39203422`. | Thấp–TB |
| Nhiều file `photobooks/`, `couple-calendar/`, `home.module.css` | Hardcode `Georgia, serif` và `font-weight: 800` + `letter-spacing: 0.16em` uppercase quá gắt ở eyebrow. | Thấp–TB |

## 4. Ma trận định hướng cải thiện theo từng phân hệ (`M01`–`M10`)

| Phân hệ / Route | Tệp CSS chính | Hiện trạng chính | Định hướng nâng cấp UI/UX & Animation |
| --- | --- | --- | --- |
| **App Shell & Chrome** (Tất cả route con) | `src/app/globals.css`, `chrome/app-chrome.module.css` | Chỉ có link `← Trang chủ`, không có điều hướng nhanh, không có thanh tiến trình đọc | Sticky glass top bar (`backdrop-filter`), breadcrumb tên phân hệ, nút **"Điều hướng"** mở slide-over **Command Drawer** 10 phân hệ (đóng bằng `Escape`/backdrop, chỉ mount khi mở để giữ sạch E2E), nút chuyển nhanh Sáng/Tối, `ScrollProgressBar` hairline rosewood và `PageTransition` |
| **Landing** (`/`) | `home/home.module.css` | Bố cục ổn nhưng tĩnh, thiếu ánh sáng nền và tương tác trên ảnh Polaroid | Ánh sáng parchment ấm radial, tiêu đề `Playfair Display` nghiêng tinh tế, stagger entrance (`os-fade-up`), nút CTA trượt mũi tên + press scale, Polaroid bọc `<TiltCard>` phản hồi 3D + sheen ấm + float nhẹ, footer pill editorial |
| **Home Dashboard** (`/`) | `home/home.module.css`, `home-dashboard.tsx` | Card đều nhau, thiếu phân cấp, loading text đơn điệu | Hero `couple_summary` phủ gradient nghệ thuật lên `lake.svg` + dải màu accent, Bento grid stagger entrance + hover lift, skeleton shimmer khi tải, count badge `tabular-nums`, sidebar nhóm lối tắt mượt hơn |
| **M10 Account Suite** (`/account`, `/account/*`) | `account/account.module.css`, `sharing.module.css` | Split auth đơn giản, directory links rời rạc | Split auth nâng bóng đa tầng + vignette ảnh, `os-scale-in` entrance, sticky sidebar directory trên desktop, hover tint/arrow, toàn bộ `.account-card` đồng bộ elevation và focus ring mượt |
| **M01 Photobooks** (`/photobooks`, `/photobooks/[bookId]`) | `photobooks/features/books/**/*.module.css` (9 file) | Dùng `Georgia`, filter & card phẳng, hiệu ứng flip cơ bản | Thẻ sách dạng linen-bound với viền gáy nhấn rosewood, hover lift + zoom ảnh bìa, filter pill mượt, 3D page flip (`cubic-bezier(0.22, 1, 0.36, 1)`) kèm bóng đổ chiều sâu & override `data-reduced-motion` |
| **M01 Diary** (`/diary`, `/diary/read`) | `diary-timeline.module.css`, `diary-reader.module.css` | Lỗi dark mode nghiêm trọng ở reader, danh sách entry thô | Thay 100% hex cứng bằng token, nền giấy đọc biên tập `.paper` có elevation dịu, rail timeline mượt kèm hover slide trên entry, stagger card grid & hover zoom ảnh |
| **M02 Media Library** (`/media`, `/media/upload`, `/media/storage`) | `app/media/media.module.css`, `media-library/**/*.module.css` (6 file) | Lỗi dark mode ở storage & viewer, dialog bật tắt khô cứng | Gallery khung ảnh sắc nét + hover zoom `scale(1.03)` (clip gọn), toolbar chọn hàng loạt tinh tế, lightbox `<dialog>` kính mờ + `os-scale-in`, storage metrics `tabular-nums` + progress bar mượt |
| **M03 Food & Places** (`/places`, `/places/*`) | `food-places/places.module.css` | Header nav và form fieldset dày đặc, phẳng | Segmented nav bar mượt, sidebar `.layout` tinh gọn, thẻ địa điểm nâng bóng nhẹ + hover lift, form/details mượt mắt |
| **M04 Travel Planner** (`/trips`, `/trips/[tripId]`) | `travel-planner/travel.module.css` | Badge warn/ok hardcode light mode, modal phẳng | Pill tabs mượt, modal backdrop blur + `os-scale-in`, stat card số mono `tabular-nums`, badge theo `--warning-*`/`--success-*`, stagger card chuyến đi |
| **M05 Couple Calendar** (`/calendar`, `/calendar/*`) | `couple-calendar/**/*.module.css` (11 file) | Lỗi dark mode nghiêm trọng ở `event-detail`, `--border` lỗi, eyebrow uppercase gắt | Thay toàn bộ hex cứng/undefined token, segmented view switch mượt, ô lịch hover mềm & đánh dấu hôm nay rõ ràng, event chip vạch rosewood trái, thẻ kỷ niệm vàng đồng + `tabular-nums` |
| **M06 Bucket List** (`/bucket-list`) | `bucket-list/workspace.module.css` | Viền trên 4px nặng nề, shadow hex cứng | Card tinh tế có thanh nhấn mảnh ở đầu, hover lift mượt, sticky glass feedback banner, phân cấp nút rõ ràng |
| **M07 Budget & Savings** (`/budget-savings`) | `budget-savings/workspace.module.css` | Progress bar mặc định trình duyệt, số liệu chưa `tabular-nums` | Custom pill `<progress>` mượt có transition fill, số tiền `tabular-nums` + `--mono`, callout `.panel` tinh tế vạch nhấn trái, hover row nhẹ |
| **M08 Special Moments** (`/special-moments`, `/capsules/*`, `/letters/*`, `/surprises/*`) | `special-moments/features/workspace/workspace.module.css` | Shim Tailwind rời rạc, card chưa mang cảm giác "vật kỷ niệm" | Tab pill mượt, thẻ thư/capsule/surprise viền vàng đồng & rosewood dịu ấm, elevation đa tầng + entrance animation, khung audio/video/ảnh đồng bộ |
| **M09 Couple Interaction** (`/interactions`, `/interactions/open/*`) | `interactions-hub.module.css`, `interaction-panel.module.css` | Dùng `--border` undefined + hardcode light error, reaction thiếu xúc giác | Reaction pill nảy nhẹ (`os-heart-pop`) khi active, comment thread rõ cấp bậc, hover mượt trên feed hub, chuẩn hóa token light/dark |
