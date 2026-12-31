# Chạy OurSpace trên máy ở nhà (Windows)

Hướng dẫn này giúp bạn chạy trang web, đăng nhập bằng hai tài khoản demo và ghép đôi để thử giao diện. **Không cần đăng ký trên web.** Git chỉ mang mã nguồn về máy. Tài khoản, dữ liệu và trạng thái ghép đôi trên máy ở nhà sẽ độc lập với máy cũ.

## 1. Chuẩn bị một lần

Cài Git, Node.js 22, Python 3.11 và Docker Desktop. Mở Docker Desktop ở chế độ Linux containers và đợi Docker khởi động xong. Trong PowerShell, chạy từng lệnh để kiểm tra.

```powershell
git --version
node --version
npm --version
python --version
docker compose version
docker info --format '{{.OSType}}'
```

Lệnh cuối cần trả về `linux`. Nếu Windows chỉ nhận lệnh `py`, dùng `py -3.11` thay cho `python` bên dưới.

## 2. Lấy mã nguồn

**Nếu chưa có dự án**, mở PowerShell tại thư mục muốn lưu mã nguồn và chạy

```powershell
git clone -b master https://github.com/MinhQuun/OurSpace.git
Set-Location OurSpace
```

**Nếu đã có dự án**, mở PowerShell trong thư mục OurSpace có `package.json`. Kiểm tra công việc đang làm và lưu các thay đổi riêng trước khi chuyển nhánh.

```powershell
git status
git switch master
git pull --ff-only origin master
```

## 3. Cài đặt và tạo tài khoản demo

Chạy hai lệnh sau trong thư mục OurSpace. Lần đầu Docker có thể mất vài phút để tải các thành phần cần thiết.

```powershell
npm ci --legacy-peer-deps
python scripts/setup_demo.py
```

Script tự tạo `.env.local`, khởi động PostgreSQL, Supabase Auth và Mailpit, rồi yêu cầu nhập mật khẩu theo thứ tự dưới đây. **Không cần sao chép `.env.example` thành `.env`.**

| Thứ tự | Tài khoản | Thao tác |
| --- | --- | --- |
| 1 | `HUIT.admin` | Nhập mật khẩu demo của Admin rồi nhấn Enter |
| 2 | `HUIT.test` | Nhập mật khẩu demo của Test rồi nhấn Enter |

Mật khẩu cần ít nhất 8 ký tự. PowerShell sẽ ẩn ký tự khi bạn gõ. Muốn dùng cùng thông tin đăng nhập như máy cũ, hãy nhập lại đúng hai mật khẩu đã chọn. Git không lưu các mật khẩu này.

Khi thấy cả hai tài khoản báo `confirmed` hoặc `already confirmed`, chạy

```powershell
npm run dev
```

Giữ cửa sổ PowerShell mở. Vào [http://127.0.0.1:3100/account](http://127.0.0.1:3100/account) và chọn **Đăng nhập**. Dùng đúng địa chỉ này để khớp với cấu hình của ứng dụng. Hai tài khoản có quyền thành viên ngang nhau. `HUIT.admin` là tên đăng nhập demo.

## 4. Ghép đôi để dùng chung một Space

1. Đăng nhập `HUIT.admin` trong cửa sổ thường và `HUIT.test` trong cửa sổ ẩn danh để giữ hai phiên riêng.
2. Ở cửa sổ Admin, mở [Ghép đôi](http://127.0.0.1:3100/account/pairing), đánh dấu ô đồng ý, chọn **Tạo lời mời** và sao chép liên kết.
3. Dán liên kết vào cửa sổ Test, đánh dấu ô đồng ý rồi chọn **Chấp nhận lời mời**.
4. Quay lại cửa sổ Admin, chọn **Làm mới trạng thái**, đánh dấu ô đồng ý rồi chọn **Xác nhận ghép đôi**. Khi thấy **Đã ghép đôi**, mở [trang chủ](http://127.0.0.1:3100/) để thử giao diện.

## 5. Chạy lại vào hôm sau

Mở Docker Desktop và PowerShell trong thư mục OurSpace. Nếu các dịch vụ Docker đã dừng, chạy cả hai lệnh. Nếu chúng vẫn chạy, chỉ cần lệnh cuối.

```powershell
python scripts/setup_demo.py
npm run dev
```

Script giữ nguyên mật khẩu các tài khoản đã xác minh. Nhấn `Ctrl+C` trong PowerShell để dừng web. Muốn dừng cả các dịch vụ Docker và giữ dữ liệu, chạy

```powershell
npm run auth:stop
npm run db:stop
```

## Khi gặp lỗi

| Dấu hiệu | Cách xử lý |
| --- | --- |
| PowerShell chặn `npm.ps1` | Dùng `npm.cmd` thay cho `npm`, ví dụ `npm.cmd run dev`. |
| Docker chưa kết nối được | Mở Docker Desktop, đợi `docker info` chạy thành công rồi chạy lại script. |
| Script báo `Existing` và dừng | Máy có cấu hình hoặc dữ liệu từ lần cài khác. Tìm lại thư mục OurSpace đã dùng với dữ liệu đó. Giữ nguyên `.env.local`, `.local` và volume PostgreSQL để tránh mất quyền truy cập. |
| Không nhận được xác minh | Mở [Mailpit](http://127.0.0.1:55434), mở thư xác minh mới nhất của tài khoản, chọn liên kết xác nhận rồi chạy lại script. |
| Trang đăng nhập chỉ cho nhập email | Dừng web, kiểm tra script đã hoàn tất, chạy lại `npm run dev` và mở đúng `http://127.0.0.1:3100/account`. Bí danh chỉ hoạt động ở chế độ phát triển cục bộ. |
| Cổng đang được sử dụng | Kiểm tra xem OurSpace đã chạy ở cửa sổ khác chưa. Web dùng cổng `3100`, PostgreSQL dùng `55432`, Auth dùng `55433` và Mailpit dùng `55434`. |

Nếu cần thử tải ảnh hoặc tệp, xem thêm [hướng dẫn thiết lập Storage](STORAGE_LOCAL.md). Script demo chỉ chuẩn bị cơ sở dữ liệu và đăng nhập.
