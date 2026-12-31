# OurSpace — Đề xuất Nâng cấp UI cho Dynamic Theme Đồng bộ Server (Cách 2)

**Trạng thái:** Proposal (Đọc & duyệt sau khi xem xét bản Cách 1 `localStorage`).  
**Ngày lập:** 31/12/2026.  
**Liên quan:** [02_DESIGN_SYSTEM_AND_TOKENS.md](02_DESIGN_SYSTEM_AND_TOKENS.md) · [03_MOTION_AND_ANIMATION_SPEC.md](03_MOTION_AND_ANIMATION_SPEC.md) · [theme-engine.ts](../../src/modules/account-platform/features/chrome/theme-engine.ts).

## 1. Bối cảnh & So sánh Cách 1 vs Cách 2

Hiện tại dự án đã triển khai **Cách 1** (`localStorage` Dynamic Color Engine với 8 preset biên tập — mặc định **Aqua**, chọn màu hex bất kỳ tự cân bằng tương phản WCAG ≥ 4.5:1, nhuộm nền giấy tùy chọn và đồng bộ một chạm từ màu nhấn Hồ sơ chung).

| Tiêu chí | Cách 1 *(Đã triển khai)* | Cách 2 *(Đề xuất nâng cấp)* |
| --- | --- | --- |
| Nơi lưu trữ | `localStorage` (`ourspace:dynamic-theme:v1`) | PostgreSQL (`account_platform.personal_preferences`) |
| Đồng bộ đa thiết bị (laptop ↔ điện thoại) | Không | Có (theo từng tài khoản) |
| Chống chớp màu khi tải trang (FOUC) | Có thể chớp nhẹ trước khi React mount | Chặn triệt để bằng cookie/SSR header |
| Độ chuẩn màu cảm nhận | Thuật toán HSL + kiểm tra WCAG luminance | Nâng cấp sang **OKLCH** đồng đều thị giác |
| Tác động DB / API / Stage 14 | Không đụng schema/API | Cần migration SQL mới + mở rộng API + test DB/E2E |

## 2. Những vấn đề UI/UX cần cải thiện khi lên Cách 2

### 2.1. Loại bỏ hoàn toàn hiện tượng chớp màu (FOUC / Hydration Flash)
- **Vấn đề ở Cách 1:** Client chỉ đọc `localStorage` sau khi JavaScript chạy (`useEffect`), nên ở lần mở trang đầu tiên trình duyệt sẽ hiện màu mặc định *Gỗ hồng* trong khoảng 50–150ms rồi mới chuyển sang màu người dùng đã chọn.
- **Hướng xử lý cho Cách 2:**
  - Server đọc `palette`, `custom_hex`, `surface_tint` (từ session DB hoặc cookie nhẹ đã ký/validate) ngay trong `src/app/layout.tsx` (Server Component) và gắn `data-palette`, `data-surface-tint` cùng `<style id="ourspace-dynamic-theme">` ngay ở HTML SSR đầu tiên.
  - Tuyệt đối vẫn **không** ghi đè `html[style]` để tránh xung đột với `--font-scale` (`e2e/account-platform/preferences/preferences.spec.ts`).

### 2.2. Quy tắc ưu tiên giữa Màu cá nhân & Màu chung của hai người (M10 D19/D22)
- **Vấn đề UI cần làm rõ:** Khi Partner A thích tông *Rêu rừng*, Partner B thích tông *Mận chín*, còn Hồ sơ chung `/account/couple` đặt màu nhấn *Biển đêm*, UI phải diễn đạt minh bạch ai đang thấy màu gì.
- **Hướng xử lý:**
  - Mặc định tuân thủ M10 D19: **Màu cá nhân của từng tài khoản không bị Partner ghi đè**.
  - Thêm chế độ 3 lựa chọn rõ ràng trong `/account/settings`:
    1. *Theo bảng màu cá nhân (Preset)*
    2. *Theo màu tùy chỉnh của riêng tôi (Custom Hex)*
    3. *Theo màu nhấn của Hồ sơ chung (Live Couple Accent — tự động đổi khi một trong hai người cập nhật ở `/account/couple`)*
  - Khi người dùng đổi màu ở `/account/couple`, hiển thị hộp thoại xác nhận nhẹ: *"Áp dụng màu này cho cả giao diện cá nhân của bạn?"* thay vì tự động đổi bất ngờ.

### 2.3. Nâng cấp từ HSL sang hệ màu cảm nhận **OKLCH**
- **Vấn đề của HSL:** Cùng giá trị độ sáng `L = 50%`, màu vàng (`#facc15`) trông rất chói trong khi xanh dương (`#1d4ed8`) lại rất tối. Các sắc phụ như `--tint`, `--gold`, chip sự kiện Calendar và biểu đồ Budget khó đồng nhất cảm giác thị giác.
- **Hướng xử lý:**
  - Chuyển `theme-engine.ts` sang không gian **OKLCH** (hoặc CSS Color 4 `oklch()` / `color-mix(in oklch, ...)` kèm fallback sRGB cho trình duyệt cũ).
  - Tự động sinh thang 10 bậc (`--accent-50` đến `--accent-900`) để dùng nhất quán cho:
    - Biểu đồ thống kê & thanh tiến độ (Budget, Bucket List, Storage).
    - Chip sự kiện Calendar (phân biệt cá nhân / chung / kỷ niệm mà không rối mắt).
    - Hỗ trợ thêm kiểm tra mù màu (protanopia / deuteranopia) khi người dùng chọn màu custom.

### 2.4. Trải nghiệm Preview & Xử lý xung đột phiên (`409 Conflict`)
- **Vấn đề UI:** Ở `/account/settings`, nếu mở hai thiết bị và lưu màu ở hai nơi cùng lúc, API hiện trả `409 Conflict`.
- **Hướng xử lý:**
  - Tích hợp **bản xem trước song song Light | Dark** ngay cạnh bảng chọn màu (một thẻ mini sáng, một thẻ mini tối hiển thị nút bấm, badge, input focus, lịch mini, thanh tiến độ).
  - Thêm cơ chế **"Xem thử tạm thời (Live Preview) → Lưu / Hủy"** rõ ràng: rời trang khi chưa lưu sẽ tự động khôi phục đúng cấu hình đã lưu trong DB (giống hành vi hiện tại của `PreferencesPanel`).
  - Khi gặp `409 Conflict`, hiển thị so sánh trực quan 2 swatch: *Bản bạn đang sửa* vs *Bản mới trên máy chủ* để người dùng chọn giữ hoặc tải lại.

### 2.5. Minh họa & Ảnh bìa thích ứng theo Theme (Adaptive Artwork)
- **Vấn đề hiện tại:** File minh họa [public/lake.svg](../../public/lake.svg) trên Landing, Login và banner Home dùng mã màu cố định (đỏ rượu/hồng ấm). Khi người dùng chuyển sang *Rêu rừng* (`sage`) hoặc *Biển đêm* (`ocean`), bức ảnh có thể hơi lệch tông.
- **Hướng xử lý:**
  - Chuyển các lớp màu trong SVG minh họa (hoặc tạo inline SVG component `LakeIllustration`) để đọc CSS variable (`var(--accent)`, `var(--gold)`, `var(--paper)`) — giúp hoàng hôn/mặt hồ tự chuyển sang tông xanh rừng dịu, xanh biển chiều hoặc tím mận lãng mạn tương ứng.
  - Bìa mặc định của Photobook (`photobook-shared.module.css` & `presentation.module.css`) sinh gradient từ `--accent` và `--tint` thay vì gradient hồng cố định.

### 2.6. Chuyển đổi Theme mượt mà bằng **View Transitions API**
- Khi người dùng đổi Preset hoặc Sáng/Tối trên trình duyệt hỗ trợ `document.startViewTransition()`, có thể thêm hiệu ứng lan tỏa vòng tròn (`clip-path: circle(...)`) từ chính vị trí nút bấm.
- **Bắt buộc** fallback ngay tức thì khi bật `prefers-reduced-motion: reduce` hoặc `:root[data-reduced-motion="reduce"]` (tuân thủ M10 D24).

### 2.7. Mở rộng thành "Mood Presets" (Không gian theo tâm trạng)
Khi đã có lưu trữ server, có thể nâng cấp Theme Picker thành bộ **Mood Presets** trọn gói (không bắt buộc, người dùng vẫn tùy biến lẻ được):
- *Màu sắc (Palette + Surface Tint)*
- *Cặp font chữ (Editorial Serif vs Modern Sans)*
- *Độ thoáng bố cục (Thoải mái / Tiêu chuẩn / Gọn gàng)*

## 3. Phác thảo kỹ thuật cho Cách 2 (Khi sẵn sàng triển khai)

1. **Migration SQL mới** (theo [06_OURSPACE_SQL_RULES.md](../06_OURSPACE_SQL_RULES.md), không sửa `0000_ourspace_baseline`):
   - Thêm các cột tùy chọn có giá trị mặc định an toàn vào `account_platform.personal_preferences`:
     - `theme_source TEXT NOT NULL DEFAULT 'preset' CHECK (theme_source IN ('preset','custom','couple'))`
     - `theme_preset TEXT NOT NULL DEFAULT 'aqua' CHECK (theme_preset IN ('aqua','rosewood','sage','ocean','amber','plum','terracotta','ink'))`
     - `theme_custom_hex TEXT CHECK (theme_custom_hex IS NULL OR theme_custom_hex ~ '^#[0-9a-f]{6}$')`
     - `theme_surface_tint BOOLEAN NOT NULL DEFAULT false`
2. **Mở rộng API `/api/profile/preferences` & `/api/profile/preferences_update`:**
   - Validate nghiêm ngặt định dạng hex, whitelist preset, giữ nguyên cơ chế `version` (optimistic concurrency) + `commandId` (idempotency) + rate limit.
3. **Đồng bộ kiểm thử:**
   - Bổ sung unit test cho OKLCH engine & migration replay check (`npm run test:requirements`).
   - Cập nhật `e2e/account-platform/preferences/preferences.spec.ts` kiểm tra lưu màu theo tài khoản A độc lập với tài khoản B và xung đột `409`.
   - Bổ sung test `320px` + `font-scale: 2.00` đảm bảo UI chọn màu mới không tràn ngang.

## 4. Checklist quyết định dành cho Product Owner (xem lại khi về nhà)

- [ ] Có muốn đồng bộ bảng màu cá nhân giữa điện thoại và máy tính không?
- [ ] Khi một người đổi màu nhấn ở `/account/couple`, người kia có nhận gợi ý cập nhật giao diện cá nhân hay giữ tách biệt hoàn toàn?
- [ ] Có cần chuyển toàn bộ minh họa `lake.svg` và bìa mặc định Photobook sang tự đổi màu theo theme không?
- [ ] Có muốn thêm **Mood Presets** (đổi cả font chữ & độ thoáng) hay chỉ cần đổi bảng màu?
- [ ] Có cần kiểm tra tương thích với chế độ mù màu (accessible palette preset) không?
