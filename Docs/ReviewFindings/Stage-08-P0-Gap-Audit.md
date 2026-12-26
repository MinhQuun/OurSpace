# M04 · Travel & Trip Planner · Kiểm kê P0 & Ma trận Đối chiếu

**Gate 08.07 đạt trên source `937c402cb4f5780cbe0893ca0084665c2ff9b180`** · [Quality #786](https://github.com/MinhQuun/OurSpace/actions/runs/51899962509) lần 1 PASS 3/3, Travel 24/24, PostgreSQL 174/174. Các ô LOCAL ghi mốc kiểm chứng ban đầu. Gate cuối chạy lại toàn bộ 13 bài tích hợp M04 cùng 12 bài Playwright trên mỗi thiết bị. 8/8 nhóm P0, 20/20 UC, 70/70 AC trong phạm vi đã duyệt, không còn phụ thuộc chặn P0.

## Baseline khởi tạo Stage 08 (25/12/2026)

- **Nguồn approved:** `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md` chứa nguyên văn `OUR_SPACE_M04_TRAVEL_TRIP_PLANNER_BRD_V1.0.md` (SHA-256 `94531050bcaaf84467360b7f4617c73dfa13e9f7db38cc4bde7264686c3d5f7d`) và `OUR_SPACE_APPROVED_POLICY_SUPPLEMENT_V1.0.md` (`DEC-01..DEC-07` nhánh A1–A5).
- **Mốc Git nền:** `eb15b8f2b1926f9862d4847e7ce89b800aa726ce` (Stage 07 M03 Food & Places `DONE`; Quality #783 attempt 2 PASS trên `9eab128b1cd001df3629e6d45acee97c90c09b27`).
- **Phạm vi có sẵn trước Stage 08:**
  - Migration `0336_food_places_trip_expense.sql` (`OS-4X0Z0A`) đã tạo `travel_planner.trips(id, title)`, `travel_planner.trip_stops(id, trip_id, place_id, position, notes)`, `travel_planner.add_place_stop(h, trip, place, note)`, và `budget_savings.expenses` / `expense_payments` / `expense_allocations` / `expense_sources` (`source_kind IN ('visit','place','trip','event','activity','booking')`).
  - Migration `0301`/`0320`/`0325` (`OS-YA23YE`, `OS-MJG8JT`) đã hỗ trợ hợp đồng lịch M05 `module='M04' AND kind='activity'` (`add_calendar_source_event`, `link_calendar_source`, `sync_calendar_source_time`, `calendar_source_review`, `unlink_calendar_source`, `cancel_calendar_event`).
  - Migration `0194`/`0198` (`media_library.media_usage_links`) đã cho phép `consumer_module='M04'` với `usage_type IN ('trip','activity','trip_recap')`.
  - Migration `0263`/`0278` đã cung cấp `create_diary_entry_with_metadata`, `read_diary_entry` và `register_photobook_with_presentation`.
  - Chưa có `src/modules/travel-planner/`, `src/server/travel-planner/`, `src/app/trips/`, `src/app/api/trips/`, `e2e/travel-planner/`.

## Phân loại ưu tiên & Phụ thuộc liên phân hệ

| Phân loại | Nội dung | Cách xử lý tại Stage 08 |
| --- | --- | --- |
| **P0 (Bắt buộc)** | `D01–D22` (phần P0), `P0-M04-01..08`, `TP-01..18`, `BR-M04-01..58`, `EX-M04-01..45`, `UC-M04-01..20`, `AC-M04-01..70`, 8 kịch bản E2E §17.1 trên Desktop Chrome & Pixel 7 | Triển khai đầy đủ migration, API, UI, ACL âm tính, unit/DB/E2E tests và Quality CI exact-SHA |
| **P1 (Ngoài gate V1.0)** | Bản đồ nhúng nhiều pin, tối ưu tuyến, ETA/giao thông thời gian thực (`D10` P1); kéo thả lịch trình nâng cao; tải chuyến đi full offline (`D21` P1); xuất PDF lịch trình dàn trang đẹp (`D22` P1) | Không tự gộp vào gate P0; giữ ranh giới P0 sạch (link chỉ đường ngoài, nút Move Up/Down/Move to Day, cảnh báo mất mạng giữ nháp + `commandId`, Basic Export JSON) |
| **P2 (Sau V1.0)** | Đặt vé/phòng bên thứ ba, OCR/email booking, AI lịch trình, trạng thái bay live, thời tiết tự động | Không triển khai |
| **Phụ thuộc Stage 09 (M06)** | `related_goal_id` trên Trip | Lưu cột nullable có kiểm tra nếu bảng/resource M06 tồn tại & đọc được; không giả lập M06 Goal hoặc tự hoàn tất Goal |
| **Phụ thuộc Stage 10 (M07 Full / OP-04)** | Đa người trả/chia phức tạp & bảng tỷ giá FX đã duyệt | Dùng trực tiếp `budget_savings.expenses` + `expense_sources` thật từ `0336` cho khoản confirmed có ACL riêng; tách tổng theo từng `currency`, tuyệt đối không bịa tỷ giá, không tạo sổ chi tiêu riêng trong M04 |
| **Phụ thuộc Stage 11–12 (M08/M09)** | Milestone đầy đủ & comment/reaction | Role `commenter` đọc Trip theo quyền, bị chặn ghi và không được xem tài liệu riêng. M04 chưa có nguồn M08 cho Recap. M08 và M09 nằm ngoài P0 của Stage 08. |

## Danh sách 12 Task Knowns Stage 08

| Task ID | Milestone | Nhóm P0 | Phạm vi AC | Trạng thái |
| --- | --- | --- | --- | --- |
| `OS-W9TM7P` | 08.01, 08.06 | P0-M04-01, P0-M04-06 | AC-M04-01..05, 07..10, 56..59, 69..70 | DONE |
| `OS-N482QJ` | 08.01 | P0-M04-01 | AC-M04-06, 31 | DONE |
| `OS-JJ5NRF` | 08.02 | P0-M04-02 | AC-M04-11..20, 48..49 | DONE |
| `OS-EB59PT` | 08.02 | P0-M04-06 | AC-M04-23..24, 58, 61, 67 | DONE |
| `OS-TCXDJ6` | 08.03 | P0-M04-03 | AC-M04-25..31, 34 | DONE |
| `OS-RB5MSZ` | 08.03, 08.05b | P0-M04-03, P0-M04-06 | AC-M04-32..33, 60, 70 | DONE |
| `OS-Q8XNFN` | 08.04 | P0-M04-04 | AC-M04-35..40 | DONE |
| `OS-CCJYST` | 08.04 | P0-M04-05 | AC-M04-21..22, 45..47 | DONE |
| `OS-VZGE7G` | 08.04 | P0-M04-05 | AC-M04-41..44 | DONE |
| `OS-CGM4VH` | 08.05 | P0-M04-05, P0-M04-07 | AC-M04-50..54 | DONE |
| `OS-C8DPNT` | 08.05b | P0-M04-07, P0-M04-08 | AC-M04-09, 55, 62..64, 68 | DONE |
| `OS-PNGPKG` | 08.06–08.07 | P0-M04-01..08 | AC-M04-01..70, 65..66, 8 E2E §17.1 | DONE |

## Đối chiếu D01–D22

| Quyết định | Ưu tiên | Task | Migration / Code / Test | Trạng thái |
| --- | --- | --- | --- | --- |
| D01 — Day/Multi-day/Domestic/Intl/Dream Trip | P0 | `OS-W9TM7P` | 0341 / `trip/` / `trips-lifecycle.spec.ts` | LOCAL |
| D02 — Chưa xác định ngày (`date_certainty`) | P0 | `OS-W9TM7P` | 0341 / `model.ts` / DB + E2E | LOCAL |
| D03 — Nhiều destinations có thứ tự | P0 | `OS-W9TM7P` | 0341 `trip_destinations`, 0348 `reorder_destinations` / UI + DB | LOCAL |
| D04 — Lifecycle + Archive tách Completed | P0 | `OS-W9TM7P`, `OS-C8DPNT` | 0341, 0347 / UI + DB | LOCAL |
| D05 — Timeline View & Planning View | P0 | `OS-JJ5NRF` | 0342 / `itinerary/` / E2E | LOCAL |
| D06 — Khu vực Unscheduled | P0 | `OS-JJ5NRF` | 0342 / `day_id IS NULL` / E2E | LOCAL |
| D07 — Add/Edit/Duplicate/Reorder/Move Activity | P0 | `OS-JJ5NRF` | 0342 / giữ ID, notes, links | LOCAL |
| D08 — Đổi ngày Trip có impact preview | P0 | `OS-N482QJ` | 0341 / `reschedule-dialog.tsx` | LOCAL · 0345 |
| D09 — Place Picker M03 trực tiếp | P0 | `OS-JJ5NRF` | 0342 / `place-picker.tsx` | LOCAL |
| D10 — Chỉ đường ngoài (P0), bản đồ nhúng (P1) | P0/P1 | `OS-JJ5NRF` | `route-stops.tsx`, không bịa tọa độ/ETA | LOCAL |
| D11 — Transport Legs đa phương tiện & TZ | P0 | `OS-TCXDJ6` | 0343 `transport_legs` / `logistics/logistics-panel.tsx` | LOCAL |
| D12 — Nhiều Accommodation Stays | P0 | `OS-TCXDJ6` | 0343 `accommodation_stays` / `logistics/logistics-panel.tsx` | LOCAL |
| D13 — Bookings & Trip Documents ACL riêng | P0 | `OS-TCXDJ6`, `OS-RB5MSZ` | 0343 + bucket `trip-documents` / `/api/trips/documents` | LOCAL |
| D14 — Packing & Preparation Checklists | P0 | `OS-Q8XNFN` | 0344 / `checklists.tsx` | LOCAL · 0344 |
| D15 — Trip Budget liên kết M07, không sổ riêng | P0 | `OS-VZGE7G` | 0344 + `budget_savings.*` / `budget.tsx` | LOCAL · 0344 |
| D16 — Đa tiền tệ, không cộng sai thiếu FX | P0 | `OS-VZGE7G` | 0344 / tổng riêng từng `currency` | LOCAL · 0344 |
| D17 — Liên kết/đồng bộ M05 Calendar Event | P0 | `OS-CCJYST` | 0345 + M05 `0320`/`0325` / `source-links.tsx` | LOCAL · 0345 |
| D18 — Hai người cùng quản lý, chống xung đột | P0 | `OS-EB59PT` | 0341–0344, 0348 / hợp nhất khác trường, 409 và giữ bản nhập khi xung đột | LOCAL |
| D19 — Completed Activity không tự tạo Visit | P0 | `OS-CCJYST` | 0345 `activity_visit_links` / xác nhận riêng | LOCAL · 0345 |
| D20 — Recap cơ bản & Travel Photobook M01 | P0 | `OS-CGM4VH` | 0346 / `recap-panel.tsx` | LOCAL · 0346 |
| D21 — Cảnh báo mạng/giữ nháp (P0), offline (P1) | P0/P1 | `OS-EB59PT` | `ActivityEditor` giữ commandId và bản nhập, `TripWorkspace` giữ bản nhập điểm đến và ngày khi ghi lỗi | LOCAL |
| D22 — Basic Export JSON (P0), PDF đẹp (P1) | P0/P1 | `OS-C8DPNT` | 0347 `export_trip` / `trip-workspace.tsx` | LOCAL |

## Đối chiếu P0-M04-01..08

| Nhóm P0 | Màn hình TP | UC | BR | AC | Task | Trạng thái |
| --- | --- | --- | --- | --- | --- | --- |
| P0-M04-01 — Trip lifecycle | TP-01..04, TP-18 | UC-01..03, UC-09 | BR-01..05, 07..11, 49 | AC-01..10, 31, 69 | `OS-W9TM7P`, `OS-N482QJ` | LOCAL |
| P0-M04-02 — Itinerary Activities | TP-05..08, TP-15 | UC-05..08, UC-15 | BR-12..20, 50..52 | AC-11..20, 48..49 | `OS-JJ5NRF` | LOCAL |
| P0-M04-03 — Transport/Stay/Booking/Docs | TP-09..11 | UC-10..12 | BR-21..29, 53, 55, 58 | AC-25..34, 60 | `OS-TCXDJ6`, `OS-RB5MSZ` | LOCAL |
| P0-M04-04 — Packing & Preparation | TP-12 | UC-13 | BR-30..35, 54 | AC-35..40 | `OS-Q8XNFN` | LOCAL · 0344 |
| P0-M04-05 — Cross-source links | TP-08, 13, 14, 17 | UC-14, 16..18 | BR-06, 36..48, 52, 56..57 | AC-21..22, 41..47, 50..54 | `OS-CCJYST`, `OS-VZGE7G`, `OS-CGM4VH` | LOCAL · 0346 |
| P0-M04-06 — Privacy & collaboration | TP-16 + toàn bộ | UC-04, UC-20 | BR-30..31, 41, 46, 58 | AC-23..24, 33, 56..61, 67, 70 | `OS-W9TM7P`, `OS-EB59PT`, `OS-RB5MSZ` | LOCAL |
| P0-M04-07 — Trip Recap & Export | TP-17, TP-18 | UC-17..18 | BR-42..48 | AC-50..54, 68 | `OS-CGM4VH`, `OS-C8DPNT` | LOCAL |
| P0-M04-08 — Archive, Trash & Restore | TP-02, TP-18 | UC-19 | BR-03, 07, 48 | AC-07, 09, 55, 62..64 | `OS-C8DPNT` | LOCAL |

## Đối chiếu TP-01..18

| Mã | Màn hình | Đường dẫn / Thành phần | Task | Trạng thái |
| --- | --- | --- | --- | --- |
| TP-01 | Travel Home | `/trips` — `overview/trips-home-library.tsx` | `OS-W9TM7P` | LOCAL |
| TP-02 | Trips Library | `/trips` — `overview/trips-home-library.tsx` | `OS-W9TM7P` | LOCAL |
| TP-03 | Create/Edit Trip | `/trips`, `/trips/[tripId]` — `trip/trip-editor.tsx` | `OS-W9TM7P`, `OS-N482QJ` | LOCAL |
| TP-04 | Trip Overview | `/trips/[tripId]` — `trip/trip-workspace.tsx` | `OS-W9TM7P` | LOCAL |
| TP-05 | Itinerary Planner | Tab `itinerary` — `itinerary/itinerary-planner.tsx` | `OS-JJ5NRF` | LOCAL |
| TP-06 | Day Detail | Tab `itinerary` — `itinerary/itinerary-planner.tsx` | `OS-JJ5NRF` | LOCAL |
| TP-07 | Activity/Stop Editor | Modal/panel — `itinerary/activity-editor.tsx` | `OS-JJ5NRF` | LOCAL |
| TP-08 | Place Picker (M03) | Modal/panel — `itinerary/place-picker.tsx` | `OS-JJ5NRF` | LOCAL |
| TP-09 | Transport Planner | Tab `transport` — `logistics/logistics-panel.tsx` | `OS-TCXDJ6` | LOCAL |
| TP-10 | Accommodation Manager | Tab `stay` — `logistics/logistics-panel.tsx` | `OS-TCXDJ6` | LOCAL |
| TP-11 | Bookings & Documents | Tab `bookings` — `logistics/logistics-panel.tsx` | `OS-TCXDJ6`, `OS-RB5MSZ` | LOCAL |
| TP-12 | Packing & Checklists | Tab `checklist` — `preparation/checklists.tsx` | `OS-Q8XNFN` | LOCAL · 0344 |
| TP-13 | Trip Budget (M07) | Tab `budget` — `preparation/budget.tsx` | `OS-VZGE7G` | LOCAL · 0344 |
| TP-14 | Trip Calendar (M05) | Tab `calendar` — `itinerary/source-links.tsx` | `OS-CCJYST` | LOCAL · 0345 |
| TP-15 | Trip Map & Route (external P0) | Tab `places` — `itinerary/route-stops.tsx` | `OS-JJ5NRF` | LOCAL |
| TP-16 | Collaboration & Permissions | Tab `settings` — `trip/permissions-panel.tsx` | `OS-W9TM7P`, `OS-EB59PT` | LOCAL |
| TP-17 | Trip Memories & Recap | Tab `memories` — `memories/recap-panel.tsx` | `OS-CGM4VH` | LOCAL · 0346 |
| TP-18 | Search, History & Archive | `/trips` + tab `settings` — `trip/trip-workspace.tsx`, `/account/trash` | `OS-W9TM7P`, `OS-C8DPNT` | LOCAL |

## Đối chiếu EX-M04-01..45 & BR-M04-01..58

Mọi quy tắc `BR-M04-01..58` và ngoại lệ `EX-M04-01..45` được gán trực tiếp theo miền:
- **Trip, ngày, điểm đến & reschedule (`BR-01..05, 07..11, 49`; `EX-01..07, 19, 39, 42`):** `OS-W9TM7P`, `OS-N482QJ` (0341, 0345, 0348).
- **Itinerary, timezone, Place Picker & chỉ đường (`BR-12..20, 50..52`; `EX-08..12, 15..16, 36..37, 41, 44`):** `OS-JJ5NRF` (0342).
- **Cộng tác, xung đột, thu hồi & mạng yếu (`BR-30..31`; `EX-13..14, 23, 32, 35, 38`):** `OS-EB59PT` (0341–0344).
- **Transport, Accommodation, Booking & Trip Documents (`BR-21..29, 53, 55, 58`; `EX-11, 19..22, 31, 40, 43`):** `OS-TCXDJ6`, `OS-RB5MSZ` (0343 + bucket `trip-documents`).
- **Checklists (`BR-30..35, 54`; `EX-23..24`):** `OS-Q8XNFN` (0344).
- **M03 Visit opt-in & M05 Calendar sync (`BR-06`; `EX-17..18, 27`):** `OS-CCJYST` (0345 + M05 0320/0325).
- **Budget & M07 Expenses (`BR-36..41, 57`; `EX-25..26`):** `OS-VZGE7G` (0344 + M07 0336).
- **Recap, Media M02, Diary & Travel Photobook M01 (`BR-42..48, 56`; `EX-28..30`):** `OS-CGM4VH` (0346).
- **Archive, Trash 30 ngày, Restore & Basic Export (`BR-03, 07, 48`; `EX-33..34, 45`):** `OS-C8DPNT` (0347).

## Đối chiếu UC-M04-01..20 & AC-M04-01..70 (Cập nhật kết quả sau từng mốc)

Mã tra cứu dưới đây nối mỗi AC với UC, task, migration và UI ở bảng trên. Kết quả local chỉ áp dụng cho mốc được ghi. Sau lỗi mobile #785, kiểm tra 08.07 đối chiếu cặp ID và tên bất kể thứ tự commit của A/B, kiểm tra GET chậm, 409 và giữ bản nhập khi mất mạng trong hai tệp E2E A và B. Tất cả AC thuộc P0. API chính là GET/POST `/api/trips`.

| Mã | Task | SQL, API, màn hình và test |
| --- | --- | --- |
| A | OS-W9TM7P, OS-N482QJ | 0341, 0348, trip.*, destination.reorder, TP-01–04/16/18, travel_planner_trips.py, trips-lifecycle.spec.ts (đủ Dream → Full, multi-dest reorder, duplicate dialog, cancelled/archived guards). |
| B | OS-JJ5NRF, OS-EB59PT | 0342, itinerary, place_options, activity.*, TP-05–08/15/16, travel_planner_itinerary.py, itinerary-collaboration.spec.ts. |
| C | OS-TCXDJ6, OS-RB5MSZ | 0343, TP-09–11, logistics, service.save, document.access, GET/POST /api/trips/documents, travel_planner_services.py, logistics.spec.ts (2 stays + TZ override + private PDF/code redaction). |
| D | OS-Q8XNFN | 0344 · preparation, PostgreSQL và Playwright preparation.spec.ts |
| E | OS-CCJYST | TP-07/14, M03 Visit, M05 0320/0325, 0345 · travel_planner_links.py và source-links.spec.ts, hai chiều + cảnh báo Booking sau dời ngày |
| F | OS-VZGE7G | TP-13, M07 0336, 0344 · trip_budget và preparation.spec.ts (single-count + tách USD/JPY), 0345 · Visit đã kiểm tra |
| G | OS-CGM4VH | 0346 · TP-17, M01/M02, travel_planner_memories.py và memories.spec.ts |
| H | OS-C8DPNT | 0347, TP-18, trip.export, export_download, trip.trash và M10 Trash, travel_planner_recovery.py với pg_dump/pg_restore, recovery.spec.ts và cleanup_trip_documents.py |
| I | OS-PNGPKG | 8/8 kịch bản §17.1 PASS desktop/mobile (`34/34` trên `937c402c` gồm 24 M04 và 10 M03/M05), review độc lập `ACCEPT` (`REV-0073`/`0074` `VERIFIED_FIXED`), Quality #786 PASS trên `937c402c` |

| AC | Tình huống | UC-M04 | Mã | Bằng chứng |
| --- | --- | --- | --- | --- |
| AC-M04-01 | Create Dream Trip không ngày | 01–03 | A | Local 08.01 |
| AC-M04-02 | Create Trip có ngày hợp lệ | 01–03 | A | Local 08.01 |
| AC-M04-03 | Nhập end trước start | 01–03 | A | Local 08.01 |
| AC-M04-04 | Dreaming chuyển Planning | 02 | A | PASS local 08.06 (`6157f636`, PG + E2E desktop/mobile) |
| AC-M04-05 | Thêm nhiều Destinations | 02–03 | A | PASS local 08.06 (`0348` reorder + PG + E2E desktop/mobile) |
| AC-M04-06 | Đổi ngày Trip | 09 | A+C+E | LOCAL · 0345 |
| AC-M04-07 | Cancel Trip | 03,09 | A | Local 08.01 |
| AC-M04-08 | Qua ngày end | 03,09 | A | Local 08.01 |
| AC-M04-09 | Archive Trip | 19 | H | Local 08.05b |
| AC-M04-10 | Duplicate Trip | 03 | A+G | PASS local 08.06 (`0348` + DuplicateTripDialog + PG + E2E desktop/mobile) |
| AC-M04-11 | Add Activity | 05–06 | B | Local 08.02 |
| AC-M04-12 | Add Activity không có giờ | 05–06 | B | Local 08.02 |
| AC-M04-13 | Add Activity chưa có ngày | 05–06 | B | Local 08.02 |
| AC-M04-14 | Move Activity sang ngày khác | 08 | B | Local 08.02 |
| AC-M04-15 | Reorder Activities | 07 | B | Local 08.02, 08.07 |
| AC-M04-16 | Add Place từ M03 | 06 | B | Local 08.02 |
| AC-M04-17 | Place gốc đổi/xóa | 06 | B | Local 08.02 |
| AC-M04-18 | Activity qua nửa đêm | 07–08 | B | Local 08.02 |
| AC-M04-19 | Activities trùng giờ | 07–08 | B | Local 08.02 |
| AC-M04-20 | Delete Activity | 07–08 | B | Local 08.02 |
| AC-M04-21 | Mark Activity Completed | 15 | B+E | LOCAL · 0345 |
| AC-M04-22 | Link Visit có sẵn | 16 | E | LOCAL · 0345 |
| AC-M04-23 | Hai người thêm Activity cùng lúc | 20 | B | Local 08.02 |
| AC-M04-24 | Hai người sửa xung đột cùng field | 20 | B | Local 08.02 |
| AC-M04-25 | Add Transport Leg | 10 | C | Local 08.03 |
| AC-M04-26 | Transport qua timezone | 10 | C | Local 08.03 |
| AC-M04-27 | Add Accommodation | 11 | C | Local 08.03 |
| AC-M04-28 | Check-out trước check-in | 11 | C | Local 08.03 |
| AC-M04-29 | Trip nhiều stays | 11 | C | Local 08.03 |
| AC-M04-30 | Add Booking | 12 | C | Local 08.03 |
| AC-M04-31 | Đổi ngày Trip có Booking | 09,12 | C | Local 08.03 |
| AC-M04-32 | Attach Trip Document | 12 | C | Local 08.03 |
| AC-M04-33 | Viewer thiếu quyền tài liệu | 12 | C | Local 08.03 |
| AC-M04-34 | Cancel Booking | 12 | C | Local 08.03 |
| AC-M04-35 | Tạo Packing List | 13 | D | LOCAL · 0344 |
| AC-M04-36 | Add/Edit Checklist Item | 13 | D | LOCAL · 0344 |
| AC-M04-37 | Hai người tick item khác nhau | 13 | D | LOCAL · 0344 |
| AC-M04-38 | Assign checklist item | 13 | D | LOCAL · 0344 |
| AC-M04-39 | All checklist Completed | 13 | D | LOCAL · 0344 |
| AC-M04-40 | Copy checklist từ Trip cũ | 13 | D | LOCAL · 0344 |
| AC-M04-41 | Add actual Expense qua Trip | 14 | F | LOCAL · 0344 |
| AC-M04-42 | Expense nhiều refs trong cùng Trip | 14 | F | LOCAL · 0344/0345 |
| AC-M04-43 | Planned vs actual budget | 14 | F | LOCAL · 0344 |
| AC-M04-44 | Expenses nhiều currency | 14 | F | LOCAL · 0344 |
| AC-M04-45 | Link Activity với M05 | 08–09,15 | E | LOCAL · 0345 |
| AC-M04-46 | Sửa giờ ở Activity đã link Event | 08–09,15 | E | LOCAL · 0345 |
| AC-M04-47 | Sync Calendar lỗi | 08–09,15 | E | LOCAL · 0345 |
| AC-M04-48 | Activity có địa chỉ hợp lệ | 06 | B | Local 08.02 |
| AC-M04-49 | Activity không có tọa độ | 06 | B | Local 08.02 |
| AC-M04-50 | Tạo Diary từ Trip | 17 | G | LOCAL · 0346 |
| AC-M04-51 | Attach media M02 | 17 | G | LOCAL · 0346 |
| AC-M04-52 | Trip Completed | 15–17 | G | LOCAL · 0346 |
| AC-M04-53 | Create Travel Photobook | 18 | G | LOCAL · 0346 |
| AC-M04-54 | Edit Photo trong M01 photobook | 18 | G | LOCAL · 0346 |
| AC-M04-55 | Trip Archived | 19 | H | Local 08.05b |
| AC-M04-56 | Create new Trip | 04 | A | Local 08.01 |
| AC-M04-57 | Share Trip | 04 | A | Local 08.01 |
| AC-M04-58 | Revoke Editor | 04,20 | B | Local 08.02 |
| AC-M04-59 | Open Private Trip URL trái quyền | 04 | A | Local 08.01 |
| AC-M04-60 | Shared Trip có private document | 04,12 | C | Local 08.03 |
| AC-M04-61 | A/B cùng sửa | 20 | B | Local 08.02 |
| AC-M04-62 | Delete Trip | 19 | H | Local 08.05b |
| AC-M04-63 | Restore Trip trong 30 ngày | 19 | H | Local 08.05b |
| AC-M04-64 | Delete Trip có links xuyên hệ | 19 | H | Local 08.05b |
| AC-M04-65 | Thực hiện luồng P0 trên mobile | 01–20 | I | PASS local 08.07 (`937c402c`, Pixel 7 `17/17` M04+M03+M05) |
| AC-M04-66 | Thực hiện luồng P0 trên desktop | 01–20 | I | PASS local 08.07 (`937c402c`, Desktop Chrome `17/17` M04+M03+M05) |
| AC-M04-67 | Network failure lúc Save | 20 | A+B | Local 08.02, 08.07 |
| AC-M04-68 | Export Trip basic | 19 | H | Local 08.05b |
| AC-M04-69 | Reload Trip đã Save | 01 | A | Local 08.01 |
| AC-M04-70 | Search theo người thiếu quyền | 04 | A+C | Local 08.05b |

## Kết quả 20 ca sử dụng tại 08.07

Nguồn `937c402c`. Mã A–I ở trên chỉ tới tệp kiểm thử cụ thể trong [PostgreSQL](../../scripts/integration_cases/) và [Playwright](../../e2e/travel-planner/). Lệnh chạy và kết quả trên hai thiết bị nằm trong [báo cáo](../BuildReports/Stage-08-Travel-Trip-Planner.md). Các kiểm tra phân quyền, số bản ghi, thời điểm và mã lỗi được thực hiện trực tiếp ở API hoặc PostgreSQL.

| UC-M04 | Ca kiểm tra | Kết quả local | Bằng chứng |
| --- | --- | --- | --- |
| 01 | Tạo Dream | PASS · ngày để trống sau khi mở lại, B bị chặn | A |
| 02 | Dream thành Plan | PASS · giữ ghi chú, thứ tự Kyoto, Tokyo, Osaka và ngày đầu | A |
| 03 | Tạo chuyến có ngày | PASS · nhận chuyến một ngày, từ chối khoảng ngược, không tự hoàn tất | A |
| 04 | Chia sẻ | PASS · Viewer, Commenter và Editor bị giới hạn theo quyền, chặn ghi sau thu hồi | A, B, C |
| 05 | Thêm ngày | PASS · ngày logic nhận ngày lịch sau xác nhận, thử lại sau mất mạng không tạo trùng | A |
| 06 | Thêm Place | PASS · dùng ID M03, ẩn tên và địa chỉ khi thiếu quyền | B |
| 07 | Sắp xếp | PASS · kiểm tra đúng thứ tự ID và tên cả khi B ghi trước A, một lệnh 409 | B |
| 08 | Chuyển ngày | PASS · giữ ID và ghi chú, chấp nhận chưa xếp ngày hoặc giờ | B |
| 09 | Dời ngày | PASS · xem trước Booking, báo lỗi đồng bộ riêng từng Event và thử lại | A, C, E |
| 10 | Di chuyển | PASS · giờ Tokyo và Los Angeles giữ nguyên khi thiết bị đặt London | C |
| 11 | Chỗ ở | PASS · hai chỗ ở, từ chối trả phòng trước nhận phòng | C |
| 12 | Đặt chỗ | PASS · đổi trạng thái có lịch sử, mã và PDF giới hạn theo quyền | C |
| 13 | Chuẩn bị | PASS · A và B đánh dấu hai mục, sao chép đặt lại tiến độ, vẫn Planning | D |
| 14 | Chi tiêu | PASS · M07 có ba liên kết nhưng chỉ tính một lần, tách USD và JPY | F |
| 15 | Hoàn tất hoạt động | PASS · chưa xác nhận thì số lượt ghé vẫn bằng 0 | B, E |
| 16 | Ghi Visit | PASS · đồng ý tạo rồi liên kết lại vẫn chỉ một Visit | E |
| 17 | Kỷ niệm | PASS · gắn ảnh M02 và Diary M01 theo quyền, Recap không suy ra lượt ghé | G |
| 18 | Sách ảnh | PASS · Draft sửa được, kiểm tra ảnh gốc và bản đã xuất bản không đổi | G |
| 19 | Lưu trữ và phục hồi | PASS · giữ nguồn, cảnh báo Place mất, khôi phục riêng tư, quá hạn bị từ chối | H |
| 20 | Cộng tác | PASS · hợp nhất khác trường, chặn xung đột cùng trường, giữ nháp khi mất mạng | A, B, D |

### Tám kịch bản §17.1

| Kịch bản | Tệp Playwright trong `e2e/travel-planner/` | Desktop Chrome | Pixel 7 |
| --- | --- | --- | --- |
| 1 · Dream, Full Plan và mở lại | `trips-lifecycle.spec.ts` | PASS | PASS |
| 2 · Đa múi giờ, thay múi giờ thiết bị | `logistics.spec.ts`, `itinerary-collaboration.spec.ts` | PASS | PASS |
| 3 · Place → Activity → Event → Visit → Media → Diary và sách | `memories.spec.ts`, `source-links.spec.ts` | PASS | PASS |
| 4 · Dời chuyến có Booking và đồng bộ lỗi một phần | `source-links.spec.ts` | PASS | PASS |
| 5 · Cộng tác, reorder, checklist, xung đột và thu hồi | `itinerary-collaboration.spec.ts`, `preparation.spec.ts` | PASS | PASS |
| 6 · PDF và Expense riêng trong chuyến chung | `logistics.spec.ts`, `preparation.spec.ts` | PASS | PASS |
| 7 · Archive, Trash, Restore và mất nguồn | `recovery.spec.ts` | PASS | PASS |
| 8 · Mất mạng, mất xác nhận, kết nối lại | `itinerary-collaboration.spec.ts`, `trips-lifecycle.spec.ts` | PASS | PASS |
