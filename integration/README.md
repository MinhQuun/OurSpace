[OurSpace](../README.md) / Kiểm thử tích hợp

# Kiểm thử tích hợp với dịch vụ local

Thử ứng dụng với PostgreSQL, Supabase Auth hoặc Storage qua
[cấu hình Vitest riêng](../config/vitest/).

## Chuẩn bị dịch vụ

Chạy từ thư mục gốc với môi trường Docker dành cho dữ liệu thử. Chọn dịch vụ
theo hàng tương ứng trong bảng bên dưới.

- **PostgreSQL.** Dựng [database và quyền runtime](../db/README.md).
- **Storage.** Bật [Storage local](../Docs/STORAGE_LOCAL.md).
- **Auth và Mailpit.** Chạy `npm run auth:start`.

Các script local tạo thông tin kết nối trong `.local/` để test đọc.

## Chọn bộ kiểm thử

| Phạm vi | Lệnh | Dịch vụ cần chạy |
| --- | --- | --- |
| Quyền runtime, giao dịch và kiểm tra quyền đọc dữ liệu | `npm run test:database` | PostgreSQL và Storage |
| Đọc, ghi và phân quyền tệp riêng tư | `npm run test:storage` | PostgreSQL và Storage |
| Xác minh email, MFA, phiên đăng nhập và khôi phục tài khoản | `npm run test:auth` | PostgreSQL, Auth và Mailpit |
| Tải artifact export từ dữ liệu và tệp thật | `npm run test:m02:artifact-live` | PostgreSQL và Storage |
| Tranh chấp khi hủy export trong lúc ghi artifact | `npm run test:m02:storage-race` | Storage |
| Đo RSS của worker export | `npm run test:m02:rss` | Storage và đủ RAM theo [runbook M02](../Docs/BuildReports/Stage-15-Operations-Runbook.md#worker-và-phép-đo) |

> [!NOTE]
> `npm run test:m02:rss:synthetic` dùng đầu vào giả lập. Chạy các ca đo RSS
> riêng theo điều kiện bộ nhớ trong runbook.

## Các lớp kiểm thử liên quan

`npm test` dùng [config unit test](../vitest.config.mjs) và chạy các test trong
`src/`.

Các ca PostgreSQL viết bằng Python nằm trong
[`scripts/integration_cases/`](../scripts/integration_cases/). Xem
[hướng dẫn scripts](../scripts/README.md) để chọn cách chạy bộ SQL, kiểm tra Auth
hoặc thử kết nối Storage qua Python. Với luồng xuyên qua trình duyệt, xem
[hướng dẫn E2E](../e2e/README.md).
