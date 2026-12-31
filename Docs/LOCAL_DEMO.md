# Đăng nhập OurSpace trên máy mới

Dùng Node.js 22, Python 3.11 và Docker Desktop đang chạy Linux containers. Mở PowerShell trong thư mục dự án đã kéo bản mới nhất từ `master`. Cần một máy chưa có cơ sở dữ liệu Docker của OurSpace và thư mục dự án chưa có cấu hình riêng.

```powershell
npm ci --legacy-peer-deps
python scripts/setup_demo.py
npm run dev
```

Lần đầu chạy, nhập mật khẩu riêng cho `HUIT.admin` rồi `HUIT.test` theo lời nhắc. Mỗi mật khẩu cần ít nhất 8 ký tự. Có thể nhập lại hai mật khẩu demo đã dùng trên máy cũ. Ký tự sẽ ẩn khi gõ. Script tạo khóa riêng trong `.env.local`, khởi động PostgreSQL, Supabase Auth và Mailpit, tạo và xác minh hai tài khoản demo trên máy này.

Mở [Đăng nhập](http://127.0.0.1:3100/account) bằng đúng địa chỉ 127.0.0.1. Dùng cửa sổ thường cho một tài khoản và cửa sổ ẩn danh cho tài khoản còn lại. Hai thành viên có quyền ngang nhau. Tên `HUIT.admin` chỉ dùng để phân biệt khi thử giao diện.

Để dùng chung một Space, mở [Ghép đôi](http://127.0.0.1:3100/account/pairing), tạo lời mời ở cửa sổ thứ nhất, mở liên kết và chấp nhận ở cửa sổ thứ hai. Quay lại cửa sổ thứ nhất, làm mới trạng thái và xác nhận ghép đôi.

## Các lần sau

Mở Docker Desktop, chạy lại `python scripts/setup_demo.py` rồi `npm run dev`. Script bỏ qua tài khoản đã xác minh và giữ nguyên mật khẩu. Nếu các dịch vụ vẫn chạy, chỉ cần `npm run dev`.

Git chỉ đồng bộ mã nguồn. Dữ liệu, phiên đăng nhập và trạng thái ghép đôi nằm riêng trên từng máy. Giữ lại `.env.local`, thư mục `.local` và volume PostgreSQL ở máy đó. Không đưa các khóa hoặc mật khẩu vào Git. Bí danh chỉ hoạt động với `npm run dev` ở cấu hình cục bộ này. Việc thiết lập [Storage cho tệp phương tiện](STORAGE_LOCAL.md) là bước riêng.
