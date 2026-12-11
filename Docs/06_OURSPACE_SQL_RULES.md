# Quy tắc đặt tên SQL của OurSpace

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
| Các index có tiền tố mã phân hệ và constraint liên quan đến tên đã đổi | Tra từng cặp trong [migration 0256](../db/migrations/0256_platform_rename_domain_schemas.sql) |

Tên hàm RPC, tham số, trường kết quả và các mã có giá trị lưu trữ như `m10.account_profile_preferences` thuộc hợp đồng với client hoặc dữ liệu đã ghi. Khi tìm tên cũ, kiểm tra ngữ cảnh trước khi thay.

Một số trường cũ như `uploaded_by`, `created_by` và `updated_by` cũng là tên trường trả về của các RPC đọc media, album và hồ sơ cặp đôi. Ở mốc 0256 chúng tiếp tục biểu thị tài khoản thực hiện thao tác. Hai cột `action` và `space_state` tham chiếu giá trị nghiệp vụ trong khóa tự nhiên hoặc khóa ghép.

## Nâng cấp và bàn giao

1. Dùng migration bổ sung. Runner dùng tên file và SHA-256 để nhận diện migration đã chạy. Giữ nguyên các file lịch sử. Gói phát hành 0256 cần chứa cả 0254 (tên người tham dự) và 0255 (thời hạn khóa phần tử) để các định nghĩa trước khi đổi schema được áp dụng theo thứ tự.
2. Khi đổi tên, kiểm tra catalog, thân hàm SQL/PLpgSQL, câu lệnh động, trigger, quyền, RLS, `search_path`, provisioning, seed, fixture và nơi gọi. Giữ quyền sở hữu và danh sách quyền thực thi khi cập nhật hàm.
3. Kiểm tra cả cài mới và nâng cấp từ dữ liệu mẫu trên database riêng. Chạy lại migration để kiểm tra khả năng lặp. Kiểm tra luồng cho phép và từ chối bằng role runtime.
4. Khi phát hành, dừng tiếp nhận truy vấn từ phiên bản cũ, chờ giao dịch đang chạy hoàn tất, áp dụng migration rồi khởi động ứng dụng và worker tương ứng. Xác minh luồng đọc/ghi trước khi mở lại lưu lượng. Nếu migration lỗi, runner rollback giao dịch. Nếu cần quay lui sau commit, dùng bản sao lưu đã xác minh hoặc migration đảo chiều đi kèm phiên bản ứng dụng phù hợp.
