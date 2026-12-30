# Quy tắc tổ chức và đặt tên SQL của OurSpace

## Đọc và sửa SQL

Mở [hướng dẫn PostgreSQL](../db/README.md) để dựng database, tra cứu theo nghiệp vụ và xử lý khi gặp lịch sử cũ.

| Phần cần đọc | Vị trí tại mốc khởi tạo |
| --- | --- |
| Schema, extension, vai trò, hàm dùng trong `DEFAULT` và `CHECK` | [bootstrap.sql](../db/schema/bootstrap.sql) |
| Toàn bộ bảng ứng dụng, cột, PK, UNIQUE và CHECK | [tables.sql](../db/schema/tables.sql) |
| Dữ liệu chính sách bắt buộc | [reference_data.sql](../db/schema/reference_data.sql) |
| Hàm theo chức năng | `db/modules/<nghiep_vu>/functions/` |
| Khóa ngoại, index, trigger, view, quyền và RLS | `foreign_keys.sql`, `indexes.sql`, `triggers.sql`, `views.sql`, `permissions.sql` tại phân hệ sở hữu hoặc `db/schema/` cho phần dùng chung |
| Dữ liệu mẫu local | [local_accounts.sql](../db/seeds/local_accounts.sql) |
| Thứ tự thực thi | [manifest.json](../db/manifest.json) |

- Một file tạo bảng chung cho toàn bộ ứng dụng. Chia mục theo schema, sắp bảng theo tên và ghi đầy đủ `CREATE TABLE schema.ten_bang`. Trình chạy tự tạo riêng bảng kỹ thuật `app_migrations.history`.
- Nhóm hàm cùng nghiệp vụ, tách nhóm đọc và ghi khi đủ lớn. Ví dụ [đọc album](../db/modules/media_library/functions/album_reads.sql) và [ghi album](../db/modules/media_library/functions/album_writes.sql). Thư mục không làm thay đổi tên schema của hàm.
- Khóa ngoại thuộc phân hệ của bảng chứa cột tham chiếu. Nạp sau khi các bảng và khóa đích đã tồn tại. Đặt helper dùng trong định nghĩa cột trước bảng. Giữ kiểm tra thân hàm của PostgreSQL khi nạp.
- Tạo file khi có nội dung. Khi thư mục có khoảng 10 file trực tiếp, rà lại nhóm nghiệp vụ trước khi chia nhỏ. Không tạo một file cho mỗi hàm.
- **Sau khi chốt mốc khởi tạo**, mọi thay đổi tiếp theo dùng migration bổ sung. Tra thêm các migration sau mốc hoặc catalog đang chạy để biết cấu trúc mới nhất.

## Định dạng

- Dùng UTF-8, thụt 4 dấu cách như `.editorconfig`, viết hoa từ khóa SQL và ưu tiên dòng tối đa 100 ký tự. Giữ nguyên chuỗi, SQL động và tên được trích dẫn nếu ngắt dòng có thể đổi kết quả.
- Mỗi cột và ràng buộc dài nằm trên dòng riêng. Tách mệnh đề truy vấn lớn, tham số dài và nhánh điều kiện. Dùng dòng trống giữa các khối logic.
- Ghi chú lý do của ràng buộc hoặc phụ thuộc khó thấy. Không dùng số migration làm tên file trong bộ khởi tạo.

## Tìm đối tượng trong DataGrip

Chọn schema theo nghiệp vụ rồi mở **Tables**. Ví dụ, `couple_calendar.events` lưu sự kiện, `media_library.albums` lưu album và `account_platform.accounts` lưu tài khoản. Mã M01–M10 vẫn dùng để tra BRD, task, sự kiện và dữ liệu xuất.

| Schema trước 0256 | Schema từ 0256 | Nghiệp vụ |
| --- | --- | --- |
| `m01` | `photobooks` | Sách ảnh và nhật ký |
| `m02` | `media_library` | Thư viện ảnh và video |
| `m03` | `food_places` | Ăn uống và địa điểm |
| `m04` | `travel_planner` | Du lịch và lịch trình |
| `m05` | `couple_calendar` | Lịch chung |
| `m06` | `bucket_list` | Danh sách mục tiêu |
| `m07` | `budget_savings` | Ngân sách và tiết kiệm |
| `m08` | `special_moments` | Khoảnh khắc đặc biệt |
| `m09` | `couple_interaction` | Tương tác cặp đôi |
| `m10` | `account_platform` | Tài khoản, cài đặt và dịch vụ dùng chung |

`app_internal` chứa hàm nội bộ và dữ liệu nền tảng. `app_migrations.history` lưu tên file và checksum của từng migration.

## Chọn tên mới

- Dùng tiếng Anh, chữ thường, `snake_case` và tên schema đầy đủ trong SQL của ứng dụng, seed và test. Tên bảng mô tả tập thực thể (`events`, `albums`) hoặc quan hệ (`event_attendance`, `album_items`).
- Đặt khóa chính đơn của thực thể mới là `id`. Với khóa ngoại, ghi rõ thực thể hoặc vai trò như `event_id`, `participant_id`, `invited_by_account_id`. Giữ khóa ghép khi cặp giá trị xác định quan hệ, ví dụ `(event_id, participant_id)`. Bảng quan hệ một-một hoặc bảng chốt theo một khóa nghiệp vụ đã có như `profiles.user_id`, `notification_preferences.account_id` và `album_media_order_sequences.album_id` giữ khóa chính trùng vai trò đó; không thêm `id` nhân tạo chỉ để đổi tên.
- Thời điểm dùng hậu tố `_at`, ngày lịch dùng `_date`. Với boolean, chọn tiền tố `is_`, `has_` hoặc `can_` khi phù hợp với ý nghĩa, chẳng hạn `is_all_day`. Bổ sung trường audit theo yêu cầu của nghiệp vụ.
- Đặt tên hàm theo hành động và đối tượng như `app_internal.invite_calendar_participant`. Index nêu bảng và cột hoặc mục đích tra cứu, constraint nêu điều kiện hoặc quan hệ, trigger nêu sự kiện và tác dụng, policy nêu đối tượng và phạm vi quyền.
- Migration mới dùng `NNNN_<nghiep_vu>_<thay_doi>.sql`. Lấy số tiếp theo sau khi đối chiếu cả migration đang làm. Thay đổi nhiều schema dùng nhóm `platform`. Ghi mã BRD liên quan trong chú thích khi cần truy vết.

## Tra tên cũ

| Đối tượng trước 0256 | Đối tượng từ 0256 |
| --- | --- |
| `m02.album` | `media_library.albums` |
| `m02.media_album` | `media_library.album_items` |
| `m05.event_attendance.invited_by` | `couple_calendar.event_attendance.invited_by_account_id` |
| Các bảng còn lại trong schema M01–M10 | Thay phần schema theo bảng trên, giữ tên bảng và cột |
| Các index có tiền tố mã phân hệ và constraint liên quan đến tên đã đổi | Tra từng cặp trong [migration 0256 ở lịch sử Git](https://github.com/MinhQuun/OurSpace/blob/98863d89d18eee82b6ac9f0af77e80791976338e/db/migrations/0256_platform_rename_domain_schemas.sql) |

Tên hàm RPC, tham số, trường kết quả và các mã có giá trị lưu trữ như `m10.account_profile_preferences` thuộc hợp đồng với client hoặc dữ liệu đã ghi. Khi tìm tên cũ, kiểm tra ngữ cảnh trước khi thay.

Một số trường cũ như `uploaded_by`, `created_by` và `updated_by` cũng là tên trường trả về của các RPC đọc media, album và hồ sơ cặp đôi. Ở mốc 0256 chúng tiếp tục biểu thị tài khoản thực hiện thao tác. Hai cột `action` và `space_state` tham chiếu giá trị nghiệp vụ trong khóa tự nhiên hoặc khóa ghép.

## Nâng cấp và bàn giao

1. Trình chạy xác minh SHA-256 cho `0000_ourspace_baseline` và từng migration phát sinh. Giữ nguyên file, đường dẫn và thứ tự đã áp dụng. Chỉ thêm file mới trực tiếp trong `db/migrations/`, bắt đầu từ `0001` của chuỗi mới. Dùng database trống khi chuyển từ chuỗi 431 file trước triển khai. Không trộn hai lịch sử hoặc sửa checksum đã ghi.
2. Khi đổi tên, kiểm tra catalog, thân hàm SQL/PLpgSQL, câu lệnh động, trigger, quyền, RLS, `search_path`, provisioning, seed, fixture và nơi gọi. Giữ quyền sở hữu và danh sách quyền thực thi khi cập nhật hàm.
3. Kiểm tra cả cài mới và nâng cấp từ dữ liệu mẫu trên database riêng. Chạy lại migration để kiểm tra khả năng lặp. Kiểm tra luồng cho phép và từ chối bằng role runtime.
4. Khi phát hành, dừng tiếp nhận truy vấn từ phiên bản cũ, chờ giao dịch đang chạy hoàn tất, áp dụng migration rồi khởi động ứng dụng và worker tương ứng. Xác minh luồng đọc/ghi trước khi mở lại lưu lượng. Nếu migration lỗi, runner rollback giao dịch. Nếu cần quay lui sau commit, dùng bản sao lưu đã xác minh hoặc migration đảo chiều đi kèm phiên bản ứng dụng phù hợp.
