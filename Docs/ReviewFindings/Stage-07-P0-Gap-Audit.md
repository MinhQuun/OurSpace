# M03 · Food & Places · kiểm kê P0

**Rà lại ngày 29/12/2026 tại `1da0ae99`** · Tám mục đã xác minh tại mốc 07.13 giữ nguyên kết luận. Hai lỗi phát hiện sau nghiệm thu đã sửa và [xác minh độc lập ngày 30/12](History/2026-12-30.md) gồm [REV-0112 về thứ tự cuộc hẹn](#rev-0112) và [REV-0113 về kết quả lọc trên Discover](#rev-0113).

## Đối chiếu ngày 24/12/2026

Source 03 trong Docs/01 trùng bản BRD ở Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs (SHA-256 `fc8805ed7c082f66d2356edb0c6ed7087762637666909cb8887b837a198bc620`). Kiểm kê trên `9abb61e6cc8bd9512d7d03742f34868ebca463f1` không có nghiệp vụ M03 trong schema food_places, API, giao diện hay test Place. Migration 0325 cung cấp giao dịch M05 với resource tổng hợp. REV-0055 chỉ xác nhận phía M05. D19 là P2, bản đồ nhúng là P1. Các yêu cầu dưới đây vẫn phải có bằng chứng độc lập với ảnh chụp giao diện.

| Task | Phạm vi | P0-M03 | AC-M03 |
|---|---|---|---|
| OS-1GMHVK | Place identity, categories and directions | 01 | 01–09,12–13,77 |
| OS-JGJEP6 | Place detail, search, edit and sharing | 02 | 10–11,14,56,66–68,76 |
| OS-NT8W0E | Place Wishlist and Collections | 03 | 15–24,79 |
| OS-HFZW97 | Date Plan and canonical Calendar schedule | 04 | 25–29,34 |
| OS-JBE1ZV | Plan lifecycle and DEC-05 | 04 | 30–33,78 |
| OS-RFCENF | Visits and participant attribution | 05 | 35–39,47,51 |
| OS-V8APHV | Independent Visit reviews | 05 | 42–46,50,61,64 |
| OS-W7M3R6 | Menu snapshots and personal preferences | 06 | 48–49,52–54 |
| OS-P2MZTS | Filtered picker and visible insights | 07 | 55–60,62,78–79 |
| OS-R3PBVK | Media and Diary references | 08 | 40–41,65,69,75 |
| OS-4X0Z0A | Trip stop and Visit expense references | 08 | 63,70–72 |
| OS-V5F2EN | Trash, portability and recovery | 08 | 73–76,80 |
| OS-787P8V | Final audit and integrated gates | 01–08 | 01–80 |

## Thiết kế và kế hoạch kiểm thử

- FP-01–04, 06, 14 dùng /places, form tạo/sửa, chi tiết theo ID, thẻ, lọc, chỉ đường ngoài. D01–04, D06, D14, D17. Owner quản lý quyền, Editor sửa, Viewer đọc. EX01–10, 31, 34, 37–38, 45, 48–50. So sánh cả quyền khi đã mở tab và sau khi mất quyền. 24 kết quả/trang, tên 180 ký tự, HTTPS, đọc gợi ý Google Maps cục bộ là lựa chọn kỹ thuật.
- FP-05 cho danh sách và Wishlist D05. Kiểm quyền cả danh sách và từng Place trước khi hiển thị thành viên. EX11–14, 44. Thử hai Editor, thao tác thêm đồng thời, xung đột thứ tự và tháo liên kết.
- FP-07 cho D07 và DEC-05. Idea chưa có Event. M05 sở hữu giờ, lịch lặp, trạng thái Event. Thử retry, hủy theo ba lựa chọn, hoãn, hoàn tất thủ công, gỡ liên kết, đổi lịch hai phía, xung đột và quyền. EX15–20, 46.
- FP-08–12 cho D08–11, D15–16. Visit có ACL riêng, từng người tự xác nhận và sở hữu Review. Media, Diary, Trip, Expense do nguồn quản lý. Kiểm từng liên kết, thiếu đích, lỗi lưu và không xóa dây chuyền. EX21–30, 32–33, 40–43, 47.
- FP-13–16 cho D12–14. Chọn trong tập đủ quyền, xác nhận trước khi tạo Plan, phân biệt số địa điểm với số lượt, kiểm mẫu số điểm và tháng theo ngày ghé. EX30, 35–36, 39, 49.
- D18, D20 áp dụng toàn bộ. Test 30 ngày, quyền bị thu hồi, khôi phục database biệt lập, hai tài khoản tổng hợp, Chromium desktop và Pixel 7. Đối chiếu lại BR01–60, UC01–18 và AC01–80 trước khi kết luận.

## Bằng chứng và review

Bằng chứng dưới đây được ghi theo từng mốc triển khai. Xem kết quả của cả tám nhóm tại mục 07.13 và [báo cáo Stage 07](../BuildReports/Stage-07-Food-Places.md).

07.01–02 · OS-1GMHVK, OS-JGJEP6. AC01–14 (phần ảnh bìa thuộc OS-R3PBVK), 56, 66–68, 76–77. directory.test.ts kiểm tra các nhóm, URL và tọa độ. places_integration.py kiểm soát grants, optimistic concurrency, retry và denied. places.spec.ts tái hiện mất phản hồi sau commit, lưu nháp xung đột, kiểm tra trình duyệt hai tài khoản và Disconnect. [REV-0056–0059](History/2026-12-24.md) VERIFIED_FIXED. Chưa kết luận cho tính năng phụ thuộc Visit, ảnh hoặc bộ lọc kết hợp.

AC09 · [REV-0060](History/2026-12-24.md) VERIFIED_FIXED. test_m03_concurrent_duplicate_signals dùng hai kết nối đồng bộ và ba trường so trùng ngoài tên.

07.03 · OS-NT8W0E (in-progress, chờ AC20). AC15–19,21–24 và phần Collections của AC79 có bằng chứng tại migration 0328, places_integration.py và collections.spec.ts hai thiết bị.

07.04 · OS-HFZW97. AC-M03-25–29,34. migration 0329 tạo date_plans/participants cùng ACL resource M03; nguồn thời gian duy nhất là Event M05 qua link nguồn. `places_integration.py` kiểm Idea không tạo Event, schedule/reschedule cập nhật cùng Event, sửa trực tiếp M05 hiển thị mới và pending sync, apply/keep/confirm xử lý xung đột, lỗi M05 rollback không để lại receipt/link/Event và retry cùng command không nhân bản, hai lệnh cạnh tranh chỉ một Event, grant/revoke/frozen. `plans.spec.ts` kiểm luồng Place Detail → Plan Date, Idea, schedule, reschedule, lỗi tạm thời rồi retry, sửa M05 rồi xác nhận sync, Private mặc định, consent chia sẻ rõ ràng và ẩn Place riêng. AC-M03-25–29,34 đạt trên PostgreSQL và desktop/Pixel 7.

07.05 · OS-JBE1ZV. AC-M03-30–33, phần Plan của AC78. migration 0330 thêm vòng đời postpone/complete/cancel, lựa chọn DEC-05 rõ ràng và lastTransition/canCancel. `places_integration.py` kiểm Postpone giữ Place/notes/participants/Event và dời lịch lại cùng Event; quá hạn không tự Completed, Complete cần xác nhận và không tạo Visit/Review; ba lựa chọn DEC-05 giữ hoặc hủy Event theo từng bên, báo denied khi thiếu quyền hủy Event, Event riêng tư không lộ hoặc bị đổi, replay idempotent, stale version/ACL/frozen. `lifecycle.spec.ts` kiểm cùng luồng trên desktop và Pixel 7. Chưa có Visit/Review/Random thật ở mốc này; AC78 đầy đủ được đối chiếu sau 07.06/07.09 và ở 07.13.

## Rà lại tại `4217c7a1` · 24/12/2026

AC-M03-09 · [REV-0069](../04_OURSPACE_REVIEW_FINDINGS.md#rev-0069) · **MEDIUM · VERIFIED_FIXED** · Hai Place khác tên, để trống URL và địa chỉ, có thể bỏ qua cảnh báo trùng khi nhập lần lượt `10.5,106.25` và `10.500, 106.250`. Biểu mẫu gửi hai chuỗi khác nhau dù chức năng chỉ đường cho cùng kết quả. Trong migration 0326, `save_place` so sánh chuỗi gốc. REV-0060 đã xử lý thứ tự ghi đồng thời. Trường hợp này xảy ra cả khi lưu tuần tự.

Migration 0327 so sánh cặp số trên cả dữ liệu đã lưu và dữ liệu mới. `test_m03_concurrent_duplicate_signals` đã qua với `1,2` và `1.00, 2.0`, kể cả bước xác nhận chi nhánh riêng.

07.10–07.12 · OS-R3PBVK, OS-4X0Z0A, OS-V5F2EN. PostgreSQL và E2E kiểm tra M02/M01, M04/M07, Thùng rác và phục hồi bản sao M03. Xem [báo cáo Stage 07](../BuildReports/Stage-07-Food-Places.md) cho lệnh, số lượng và SHA. Phục hồi giữ quyền hiện tại và báo Media thiếu.

## 07.13 · Đối chiếu nghiệm thu tám nhóm

| Nhóm | AC và hành vi | Bằng chứng nguồn và kiểm thử |
|---|---|---|
| P0-M03-01 | 01–09, 12–13, 47, 77 · Loại, chi nhánh, nhập URL và nhập tay, chỉ đường, tổng quan FP-01, Favorite shortcut | 0326–0327, 0340, directory.test.ts, test_m03_private_directory, test_m03_concurrent_duplicate_signals, test_m03_overview_visible_previews, places.spec.ts, overview.spec.ts |
| P0-M03-02 | 10–11, 14, 56, 66–68, 76, 79 · ID ổn định, tìm kiếm, thẻ, sửa và lưu trữ theo quyền, xử lý xung đột | 0326–0327, test_m03_live_grants_and_conflict, places.spec.ts, discover.spec.ts |
| P0-M03-03 | 15–24, 79 · Wishlist và Collection riêng, nhiều membership, quyền Place và danh sách độc lập | 0328, test_m03_collection_acl_and_order, test_m03_visits_history_and_participants, collections.spec.ts |
| P0-M03-04 | 25–34, 78 · Idea, lịch M05, đổi lịch, hoãn, hoàn tất, hủy và gỡ liên kết | 0329–0330, test_m03_plan_*, plans.spec.ts, lifecycle.spec.ts. Lỗi rollback, retry cùng lệnh và hai lệnh cạnh tranh giữ một Event active |
| P0-M03-05 | 35–39, 42–47, 50–51, 61, 64, 78 · Visit độc lập, xác nhận riêng, Review theo tác giả và mẫu số được xem | 0331–0332, test_m03_visits_history_and_participants, test_m03_review_attribution_and_visible_averages, visits.spec.ts, reviews.spec.ts |
| P0-M03-06 | 48–49, 52–54 · Món tùy chọn, giá chụp theo Visit, Favorite và Revisit theo người | 0333, test_m03_menu_snapshots_and_preferences, menu.spec.ts |
| P0-M03-07 | 55–63, 78–79 · Bộ lọc, Favorite deep-link, Picker cần xác nhận, đếm Place/Visit riêng, tháng theo ngày ghé, chi tiêu M07 theo phạm vi | 0334, 0336, 0339, test_m03_discovery_and_visible_insights, test_m03_discovery_visible_spending, discover.spec.ts, overview.spec.ts. Mỗi Expense chỉ tính một lần theo tiền tệ |
| P0-M03-08 | 40–41, 65, 69–75, 80 · M02/M01/M04/M05/M07, Trash 30 ngày, phục hồi ID và liên kết theo quyền | 0335–0338, test_m03_media_and_diary_references, test_m03_trip_and_expense_references, test_m03_trash_restore_and_missing_media, test_m03_portability_isolated_restore, references.spec.ts, trip-expense.spec.ts, portability.spec.ts |

Các ca PostgreSQL và E2E được chạy trên dữ liệu tổng hợp. Final local `npm run test:db` đạt 161/161 trong 2.046,964 giây; authenticated M03 desktop/mobile đạt 36/36 (18/18 mỗi thiết bị) trong 76 giây trên source `56c3059519edf9dfc444572909e78345f7f3da25`. [REV-0071](../04_OURSPACE_REVIEW_FINDINGS.md#rev-0071) và [REV-0072](../04_OURSPACE_REVIEW_FINDINGS.md#rev-0072) được reviewer độc lập kiểm tra lại. Quality #783 attempt 2 PASS cả `postgres`, `application`, `verify` trên exact `master` SHA `9eab128b1cd001df3629e6d45acee97c90c09b27`. Tại mốc 07.13, Knowns xác nhận 13/13 task DONE. Cả tám mục của Stage 07 tại thời điểm đó đều VERIFIED_FIXED.

## REV-0112

**MEDIUM · VERIFIED_FIXED · FP-01 · `75f0c2c4`** · Danh sách “Kế hoạch sắp tới” có thể bỏ mất cuộc hẹn gần nhất khi có nhiều múi giờ. Đã kiểm tra tại `1da0ae99`.

Trong `db/migrations/0340_food_places_overview.sql` dòng 7–16, `food_places.overview` lọc các cuộc hẹn có giờ theo `e.start_at >= now()`, rồi xếp theo `e.start_local` trước `LIMIT 5`. Dòng 36–37 giữ thứ tự đó khi trả JSON. Biểu mẫu cho chọn múi giờ trong `src/modules/food-places/plans/model.ts` và `plans.tsx`. Thành phần `overview.tsx` dòng 73–82 hiện đúng thứ tự phản hồi và chỉ in giờ địa phương.

**Cách tái hiện** · Trước 12 giờ UTC ngày 04/01/2027, tạo sáu kế hoạch có giờ, cùng ngày đó, đều ở trạng thái scheduled với Event đã xác nhận và người xem có quyền đọc cả hai phía.

| Kế hoạch | Múi giờ | Giờ trên lịch | Giờ UTC |
|---|---|---|---|
| A | Asia/Ho_Chi_Minh | 19:00 | 12:00 |
| B đến F | America/New_York | 08:00 đến 12:00, cách nhau một giờ | 13:00 đến 17:00 |

Theo thời điểm thực, năm mục đầu là A–E. Sắp theo giờ địa phương lấy B–F và loại A. Đã đối chiếu hai múi giờ bằng `Intl.DateTimeFormat` và kiểm tra thứ tự trước khi giới hạn. Đây là kết luận từ SQL và mô phỏng dữ liệu. Ca `test_m03_overview_visible_previews` hiện có một Plan nên chỉ kiểm tra được việc hiển thị.

**Hướng sửa và xác minh** · Dùng thời điểm tuyệt đối cho các cuộc hẹn có giờ trong cả bước chọn năm mục và bước tổng hợp JSON. Quy định cách quy đổi sự kiện cả ngày theo lịch của người xem, giữ khóa phụ theo ID. Bổ sung ca sáu Plan trên, kiểm tra ID và thứ tự trả về ở API lẫn giao diện.

**OS-JNGNWX · 07.20** · Migration 0423 dùng `start_at` cho cuộc hẹn có giờ. Sự kiện cả ngày được tính từ nửa đêm trong múi giờ của người xem và vẫn xuất hiện trong ngày đó. Bước giới hạn và bước tổng hợp cùng dùng `begins_at` rồi ID. `test_m03_overview_orders_before_limiting_in_viewer_calendar` kiểm tra thứ tự, quyền xem, hai lịch địa phương và trường hợp trùng giờ. Trên ego-browser, năm ID trong link khớp API theo thứ tự A–E ở cả 1908 px và 390 px.

## REV-0113

**LOW · VERIFIED_FIXED · FP-14, FP-15 · `7775e94e`** · Lỗi trả về muộn từ “Chọn ngẫu nhiên” xóa kết quả của bộ lọc mới trên Discover. Đã tái hiện tại `1da0ae99`.

Trong `src/modules/food-places/discover/discover.tsx`, người dùng vẫn có thể gửi bộ lọc ở dòng 129–140 khi đang chờ chọn ngẫu nhiên. Mỗi lần đổi bộ lọc, dòng 57 tăng `generation.current`. Hàm `pick()` kiểm tra giá trị này trước khi nhận kết quả thành công ở dòng 109–112. Nhánh `catch` ở dòng 113–115 luôn gọi `setResult(undefined)` và `setError(...)`, kể cả khi bộ lọc đã đổi.

**Cách tái hiện**

1. Mở Discover với một danh sách có kết quả. Nhấn “Chọn ngẫu nhiên” và giữ yêu cầu có tham số `seed` chưa trả về.
2. Nhập từ khóa khác rồi áp dụng bộ lọc. Cho yêu cầu mới hoàn tất và kiểm tra danh sách mới đã hiện.
3. Trả HTTP 503 cho yêu cầu có `seed` ở bước 1. Danh sách mới biến mất, màn hình báo “Chưa nhận được xác nhận. Hãy thử lại.” dù việc lọc đã thành công.

Đã chạy logic của `DiscoverScreen` và `src/modules/food-places/client.ts` trong bộ thử cô lập với React hooks, biểu mẫu và phản hồi mạng mô phỏng. Ca hiện có trong `e2e/food-places/discover.spec.ts` thao tác tuần tự nên chưa kiểm tra thứ tự phản hồi này.

**Hướng sửa và xác minh** · Kiểm tra `generation` cả trong nhánh lỗi hoặc hủy yêu cầu cũ khi đổi bộ lọc. Đảm bảo trạng thái `picking` không khóa nút sau khi đổi bộ lọc. Bổ sung ca hồi quy theo ba bước trên, kiểm tra danh sách mới vẫn còn, không hiện cảnh báo cũ và có thể chọn ngẫu nhiên lần nữa.

**OS-JNGNWX · 07.20** · Discover vô hiệu hóa lượt chọn cũ khi lọc, xóa bộ lọc, chuyển trang hoặc tải lại. Cả kết quả, lỗi và thao tác mở lại nút đều phụ thuộc vào lượt hiện hành. [Kiểm thử trên ego-browser](History/2026-12-29.md#os-jngnwx) xác nhận 503 cũ không xóa danh sách mới. Lỗi của lượt hiện hành vẫn có thông báo và nút tải lại.
