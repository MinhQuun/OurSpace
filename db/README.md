[OurSpace](../README.md) / PostgreSQL

# PostgreSQL của OurSpace

[Tra bảng](#mục-lục-202-bảng) · [Dựng local](#dựng-môi-trường-local) ·
[Thêm migration](#thêm-thay-đổi-mới)

> [!NOTE]
> [`schema/tables.sql`](schema/tables.sql) mô tả các bảng ở mốc
> `0000_ourspace_baseline`. Tra `CREATE TABLE <schema>.<tên_bảng>`, rồi đọc
> [`migrations/`](migrations/) theo thứ tự tên file hoặc mở database đã nâng cấp
> trong DataGrip để xem schema đang dùng.

## Mục lục 202 bảng

Cột giữa mở đúng mục trong `tables.sql` trên GitHub. Cột cuối mở thư mục chứa hàm và các đối tượng liên quan.

| Nghiệp vụ | Định nghĩa bảng | SQL liên quan |
| --- | --- | --- |
| M01 · Sách ảnh và nhật ký | [18 bảng](schema/tables.sql#L2498) | [photobooks](modules/photobooks/) |
| M02 · Thư viện ảnh và video | [17 bảng](schema/tables.sql#L2167) | [media_library](modules/media_library/) |
| M03 · Ăn uống và địa điểm | [18 bảng](schema/tables.sql#L1929) | [food_places](modules/food_places/) |
| M04 · Du lịch và lịch trình | [17 bảng](schema/tables.sql#L3191) | [travel_planner](modules/travel_planner/) |
| M05 · Lịch cặp đôi | [15 bảng](schema/tables.sql#L1433) | [couple_calendar](modules/couple_calendar/) |
| M06 · Mong muốn và mục tiêu | [16 bảng](schema/tables.sql#L782) | [bucket_list](modules/bucket_list/) |
| M07 · Ngân sách và tiết kiệm | [23 bảng](schema/tables.sql#L1011) | [budget_savings](modules/budget_savings/) |
| M08 · Khoảnh khắc đặc biệt | [21 bảng](schema/tables.sql#L2807) | [special_moments](modules/special_moments/) |
| M09 · Tương tác cặp đôi | [12 bảng](schema/tables.sql#L1723) | [couple_interaction](modules/couple_interaction/) |
| M10 · Tài khoản và cài đặt | [31 bảng](schema/tables.sql#L15) | [account_platform](modules/account_platform/) |
| Dùng chung · `app_internal` | [14 bảng](schema/tables.sql#L555) | [schema](schema/) |

## Tra theo loại đối tượng

| Muốn xem | Mở file |
| --- | --- |
| Extension, schema, vai trò và hàm dùng trong DEFAULT hoặc CHECK | [bootstrap.sql](schema/bootstrap.sql) |
| Cột, kiểu, giá trị mặc định, khóa chính, UNIQUE và CHECK | [tables.sql](schema/tables.sql) |
| Hạn mức, vai trò tài nguyên, danh mục và cảm xúc mặc định | [reference_data.sql](schema/reference_data.sql) |
| Khóa ngoại, index, view, trigger và quyền | File tương ứng ở [modules](modules/) hoặc [schema](schema/) cho phần dùng chung |
| Hàm xử lý nghiệp vụ | `modules/<nghiep_vu>/functions/` |
| Dữ liệu mẫu để phát triển | [seeds/local_accounts.sql](seeds/local_accounts.sql) |
| Thứ tự nạp đầy đủ | [manifest.json](manifest.json) |

Ví dụ, tìm `CREATE TABLE media_library.albums` để xem cột `cover_media_id`.
Đọc [khóa ngoại](modules/media_library/foreign_keys.sql) để biết khi nào có thể xóa ảnh.
Hàm `app_internal.read_album_detail` nằm trong [album_reads.sql](modules/media_library/functions/album_reads.sql).
Hàm `app_internal.set_album_cover` nằm trong [album_writes.sql](modules/media_library/functions/album_writes.sql).
Đường dẫn cho biết nghiệp vụ sở hữu hàm. Tên schema PostgreSQL vẫn theo hợp đồng với ứng dụng.

## Dựng môi trường local

Chạy tại thư mục gốc với Docker Desktop, Python 3.11 và Node.js theo
[README gốc](../README.md).

```sh
npm run db:start
npm run db:migrate
npm run db:seed
npm run db:runtime
```

`db:seed` thêm hai tài khoản mẫu. Bỏ qua bước này khi cần database chỉ có dữ liệu nền.
`db:runtime` cấp quyền cho tiến trình ứng dụng. Khi cần thử đăng nhập và lưu tệp, chạy
`npm run auth:start` và `python scripts/local_storage.py start`.

## Cách trình chạy hoạt động

[Trình chạy](../scripts/migrate_db.py) giữ khóa giao dịch PostgreSQL trong suốt lần chạy.
Nó tạo bảng `app_migrations.history`, áp dụng baseline theo
[manifest](manifest.json), rồi áp dụng các migration theo thứ tự tên. Thứ tự
baseline cho phép tạo đủ hai đầu của quan hệ vòng trước khi thêm khóa ngoại
và nạp hàm theo phụ thuộc.

Mỗi file SQL trong `schema/` và `modules/` phải xuất hiện đúng một lần trong manifest.
Baseline có một dòng lịch sử và một checksum SHA-256 bao gồm đường dẫn, thứ tự
và nội dung SQL đã chuẩn hóa xuống dòng LF. Mỗi migration có một dòng và
checksum nội dung riêng. Lần chạy lại xác minh các checksum đã ghi và áp dụng
những mục còn thiếu. Nếu một file lỗi, PostgreSQL hoàn tác cả giao dịch.
Nếu checksum khác hoặc thiếu file đã áp dụng, dừng và đối chiếu với Git. Không tự sửa lịch sử.

## Chuyển từ bộ 431 migration cũ

<details>
<summary>Các bước dựng lại database local từ mốc baseline</summary>

Đây là mốc khởi tạo mới trước triển khai. Ứng dụng không tự chuyển dữ liệu từ chuỗi cũ.
Trình chạy từ chối database còn lịch sử cũ hoặc có schema ứng dụng mà thiếu mốc khởi tạo.

1. Dừng các tiến trình ứng dụng và worker đang kết nối tới database local.
2. Trong DataGrip, kết nối tới database `postgres` của dịch vụ `db` tại `127.0.0.1:55432`. Xác nhận đúng database đích `ourspace` thuộc `ourspace_owner`.
3. Khi cần giữ bản cũ, đổi tên `ourspace` sang tên chưa dùng. Tạo database trống `ourspace` với cùng chủ sở hữu từ `template0`. Thao tác này chỉ áp dụng cho database ứng dụng local. Giữ nguyên Auth, Storage và các volume dùng chung.
4. Chạy các lệnh dựng môi trường ở trên. Chạy lại `npm run db:migrate` và kiểm tra danh sách tên, checksum trong `app_migrations.history`.

Nếu phải quay lại, dùng đồng bộ phiên bản ứng dụng, trình chạy và database cũ.
[Mã nguồn trước chuyển đổi](https://github.com/MinhQuun/OurSpace/tree/98863d89d18eee82b6ac9f0af77e80791976338e/db/migrations)
giữ đủ 431 file. Chỉ phục hồi bản sao lưu cũ với phiên bản tương ứng trên database riêng.

</details>

## Thêm thay đổi mới

Thêm file trực tiếp vào [`db/migrations/`](migrations/) theo mẫu
`NNNN_<mo_ta_thay_doi>.sql`. Dùng số kế tiếp chưa sử dụng và mô tả đối tượng bị
ảnh hưởng. Giữ nguyên baseline và các migration đã áp dụng.
Không đưa các migration phát sinh vào manifest. Viết SQL chạy được trong giao dịch,
không chèn lệnh psql hoặc tự mở và đóng giao dịch. Trình chạy dành riêng hai dấu phân cách
`$runner$` và `$source$`.

Chạy [kiểm tra manifest](../scripts/test_sql_baseline.py) bằng `npm run test:requirements`.
Kiểm tra cài mới, nâng cấp có dữ liệu, chạy lặp và quyền runtime theo
[quy tắc SQL](../Docs/06_OURSPACE_SQL_RULES.md). Bốn nhóm PostgreSQL của CI chạy bằng
`python scripts/quality_postgres.py 1` rồi lặp với 2, 3 và 4.
