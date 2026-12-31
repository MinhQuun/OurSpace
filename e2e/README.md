[OurSpace](../README.md) / Kiểm thử E2E

# Kiểm thử E2E với Playwright

[Chuẩn bị](#chuẩn-bị) · [Chọn bộ kiểm thử](#chọn-bộ-kiểm-thử) ·
[Lọc một ca](#chọn-một-ca-theo-nghiệp-vụ)

## Chuẩn bị

Chạy từ thư mục gốc repo. Cài dependency theo [README gốc](../README.md), tải
Chromium và tạo bản build trước khi chạy các bộ dùng `next start`.

```sh
npx playwright install chromium
npm run build
```

Nếu chạy project `mobile-webkit` trong bộ Auth, cài thêm WebKit bằng
`npx playwright install webkit`. Workflow Quality dùng `--with-deps` trên Linux.

## Chọn bộ kiểm thử

> [!TIP]
> `npm run test:e2e` chạy smoke scaffold. Với ca nghiệp vụ, chọn config, project
> và spec trong bảng bên dưới.

| Bộ | Cách chạy | Môi trường |
| --- | --- | --- |
| Smoke | `npm run test:e2e` | [Config mặc định](../playwright.config.ts) tự mở web ở cổng `3101` và chạy [spec scaffold](smoke/scaffold.spec.ts) trên Chromium desktop và mobile. |
| Auth và tài khoản | `npm run test:auth-http` | [Config Auth](../config/playwright/auth.config.ts) mở web ở `3102`, đọc thông tin runtime DB local và dùng Auth ở `55433`. Có các project `http`, `desktop`, `mobile` và `mobile-webkit`. |
| Media và các nghiệp vụ | `npx playwright test --config config/playwright/media.config.ts` | [Config media](../config/playwright/media.config.ts) quản lý web ở `3103` và WS cộng tác ở `1240`. Chuẩn bị PostgreSQL, quyền runtime và Storage local. Giữ Auth local chạy khi ca kiểm thử dùng provider. |
| Luồng liên module Stage 14 | `node scripts/run_stage14_e2e.mjs cross` | [Trình chạy cô lập](../scripts/run_stage14_e2e.mjs) chuẩn bị Docker và địa chỉ web cho [config Stage 14](../config/playwright/stage14.config.ts). Chạy trên dữ liệu thử. |
| Khôi phục M01 | `npm run test:m01:recovery` | [Script khôi phục](../scripts/photobook_recovery_drill.mjs) cấp database đích và fixture cho [config recovery](../config/playwright/recovery.config.ts). |

Với các bộ cần dịch vụ local, xem [cách dựng PostgreSQL](../db/README.md) và
[Storage local](../Docs/STORAGE_LOCAL.md). Giữ trống các cổng web và WS mà bộ
kiểm thử tự quản lý, kể cả khi đang chạy ứng dụng demo trên cổng `3100`.

## Chọn một ca theo nghiệp vụ

Ví dụ, kiểm thử luồng chọn ảnh HEIC và hiển thị ảnh xem trước trong album trên
Chromium desktop. Bỏ `--list` sau khi xác nhận bộ lọc chọn đúng ca.

```sh
npx playwright test --config config/playwright/media.config.ts e2e/media-library/albums/library.spec.ts --project=desktop --grep HEIC --list
```

## Tra cứu cấu hình và fixture

- Các spec được nhóm theo [M01–M10](../src/README.md). Kiểm tra `testMatch` trước
  khi chạy một đường dẫn mới vì mỗi project chỉ nhận các spec được cấu hình.
- Các helper dùng chung nằm trong [`support/`](support/). Nguồn và checksum ảnh
  mẫu nằm trong [README fixture HEIC](media-library/fixtures/README.md).
- [Workflow Quality](../.github/workflows/quality.yml) ghi các nhóm kiểm thử và
  bước chuẩn bị dùng trong CI.
