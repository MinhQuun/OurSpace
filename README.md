<h1 align="center">OurSpace</h1>

<p align="center">Không gian riêng cho hai người lưu ảnh, viết nhật ký, lên lịch và quản lý các kế hoạch chung.</p>

<p align="center">
  <img src="public/lake.svg" width="360" alt="Minh họa hồ và rừng thông lúc hoàng hôn trong OurSpace">
</p>

**[Chạy demo](#chạy-bản-demo-trên-windows)** · **[Mã nguồn](src/README.md)** ·
**[Kiểm thử](#phát-triển-và-kiểm-thử)** · **[Tài liệu](Docs/README.md)** ·
**[Vận hành](#vận-hành-và-bàn-giao)**

Ứng dụng dùng Next.js App Router, TypeScript và PostgreSQL. Supabase Auth xử lý
đăng nhập, còn Supabase Storage lưu tệp riêng tư.

## Chạy bản demo trên Windows

### Chuẩn bị

Chuẩn bị Git, Node.js 22, Python 3.11 và Docker Desktop ở chế độ Linux
containers. Node.js 22 là phiên bản dùng trong hướng dẫn demo. Mức tối thiểu
khai báo trong [package.json](package.json) là 20.19.0.

### Cài đặt và khởi động

Mở PowerShell ở thư mục chứa `package.json` và chạy các lệnh sau.

```powershell
npm ci --legacy-peer-deps
python scripts/setup_demo.py
npm run dev
```

Bước thiết lập tạo `.env.local`, khởi động PostgreSQL, Auth và Mailpit, rồi yêu
cầu nhập mật khẩu cho hai tài khoản demo.

### Đăng nhập và ghép đôi

Mở **[trang đăng nhập local](http://127.0.0.1:3100/account)**. Dùng
[hướng dẫn demo](Docs/LOCAL_DEMO.md) để lấy mã nguồn, xác minh tài khoản, ghép đôi
và xử lý lỗi thường gặp.

> [!TIP]
> Để thử tải ảnh hoặc tệp, bật thêm [Storage local](Docs/STORAGE_LOCAL.md).

## Phát triển và kiểm thử

| Tài liệu | Dùng khi cần |
| --- | --- |
| [Bản đồ mã nguồn M01–M10](src/README.md) | Tìm route, mã nghiệp vụ, SQL hoặc test của một module |
| [PostgreSQL](db/README.md) | Dựng database, chạy migration hoặc tra định nghĩa bảng |
| [Script](scripts/README.md) | Dựng môi trường, kiểm tra hoặc chạy worker |
| [Kiểm thử tích hợp](integration/README.md) | Chạy test dùng PostgreSQL, Auth hoặc Storage thật |
| [Kiểm thử E2E](e2e/README.md) | Chạy smoke test hoặc chọn bộ Playwright theo nghiệp vụ |
| [Mục lục tài liệu](Docs/README.md) | Tìm quy ước mã nguồn, thiết kế giao diện hoặc yêu cầu đã duyệt |

### Các lệnh kiểm tra thường dùng

```sh
npm run lint
npm run typecheck
npm test
npm run test:requirements
```

Các lệnh trên lần lượt chạy ESLint, kiểm tra kiểu TypeScript, chạy unit test trong
`src/` và kiểm tra dữ liệu yêu cầu cùng các quy tắc của repo. Lệnh tương ứng với
từng nhóm kiểm tra CI nằm trong [workflow Quality](.github/workflows/quality.yml).

## Vận hành và bàn giao

- [Runbook Stage 15](Docs/BuildReports/Stage-15-Operations-Runbook.md) hướng dẫn
  cấu hình dịch vụ, migration, triển khai, rollback và phục hồi.
- [Bàn giao cuối Stage 15](Docs/BuildReports/Stage-15-Final-Handoff.md) ghi lại
  phạm vi đã kiểm chứng và các điều kiện còn chờ trước khi triển khai.
