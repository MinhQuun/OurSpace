# M04 · Travel & Trip Planner · Kiểm kê P0 & Ma trận Đối chiếu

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
| **Phụ thuộc Stage 11–12 (M08/M09)** | Milestone đầy đủ & comment/reaction | Role `commenter` trên Trip được thực thi đầy đủ (đọc Trip được phép, chặn write, ẩn tài liệu riêng); Recap đọc liên kết M08 nếu có quyền |

## Danh sách 12 Task Knowns Stage 08

| Task ID | Milestone | Nhóm P0 | Phạm vi AC | Trạng thái |
| --- | --- | --- | --- | --- |
| `OS-W9TM7P` | 08.01 | P0-M04-01, P0-M04-06 | AC-M04-01..05, 07..10, 56..59, 69..70 | IN_PROGRESS |
| `OS-N482QJ` | 08.01 | P0-M04-01 | AC-M04-06, 31 | IN_PROGRESS |
| `OS-JJ5NRF` | 08.02 | P0-M04-02 | AC-M04-11..20, 48..49 | TODO |
| `OS-EB59PT` | 08.02 | P0-M04-06 | AC-M04-23..24, 58, 61, 67 | TODO |
| `OS-TCXDJ6` | 08.03 | P0-M04-03 | AC-M04-25..31, 34 | TODO |
| `OS-RB5MSZ` | 08.03 | P0-M04-03, P0-M04-06 | AC-M04-32..33, 60, 70 | TODO |
| `OS-Q8XNFN` | 08.04 | P0-M04-04 | AC-M04-35..40 | TODO |
| `OS-CCJYST` | 08.04 | P0-M04-05 | AC-M04-21..22, 45..47 | TODO |
| `OS-VZGE7G` | 08.04 | P0-M04-05 | AC-M04-41..44 | TODO |
| `OS-CGM4VH` | 08.05 | P0-M04-05, P0-M04-07 | AC-M04-50..54 | TODO |
| `OS-C8DPNT` | 08.05 | P0-M04-07, P0-M04-08 | AC-M04-09, 55, 62..64, 68 | TODO |
| `OS-PNGPKG` | 08.06 | P0-M04-01..08 | AC-M04-01..70, 65..66, 8 E2E §17.1 | TODO |

## Đối chiếu D01–D22

| Quyết định | Ưu tiên | Task | Migration / Code / Test dự kiến | Trạng thái |
| --- | --- | --- | --- | --- |
| D01 — Day/Multi-day/Domestic/Intl/Dream Trip | P0 | `OS-W9TM7P` | 0341 / `trip/` / `trips-lifecycle.spec.ts` | NOT_RUN |
| D02 — Chưa xác định ngày (`date_certainty`) | P0 | `OS-W9TM7P` | 0341 / `model.ts` / DB + E2E | NOT_RUN |
| D03 — Nhiều destinations có thứ tự | P0 | `OS-W9TM7P` | 0341 `trip_destinations` / UI + DB | NOT_RUN |
| D04 — Lifecycle + Archive tách Completed | P0 | `OS-W9TM7P`, `OS-C8DPNT` | 0341, 0345 / UI + DB | NOT_RUN |
| D05 — Timeline View & Planning View | P0 | `OS-JJ5NRF` | 0342 / `itinerary/` / E2E | NOT_RUN |
| D06 — Khu vực Unscheduled | P0 | `OS-JJ5NRF` | 0342 / `day_id IS NULL` / E2E | NOT_RUN |
| D07 — Add/Edit/Duplicate/Reorder/Move Activity | P0 | `OS-JJ5NRF` | 0342 / giữ ID, notes, links | NOT_RUN |
| D08 — Đổi ngày Trip có impact preview | P0 | `OS-N482QJ` | 0341 / `reschedule-dialog.tsx` | NOT_RUN |
| D09 — Place Picker M03 trực tiếp | P0 | `OS-JJ5NRF` | 0342 / `place-picker.tsx` | NOT_RUN |
| D10 — Chỉ đường ngoài (P0), bản đồ nhúng (P1) | P0/P1 | `OS-JJ5NRF` | `route-stops.tsx`, không bịa tọa độ/ETA | NOT_RUN |
| D11 — Transport Legs đa phương tiện & TZ | P0 | `OS-TCXDJ6` | 0343 `transport_legs` / `transport-panel.tsx` | NOT_RUN |
| D12 — Nhiều Accommodation Stays | P0 | `OS-TCXDJ6` | 0343 `accommodation_stays` / `accommodation-panel.tsx` | NOT_RUN |
| D13 — Bookings & Trip Documents ACL riêng | P0 | `OS-TCXDJ6`, `OS-RB5MSZ` | 0343 + bucket `trip-documents` / `/api/trips/documents/*` | NOT_RUN |
| D14 — Packing & Preparation Checklists | P0 | `OS-Q8XNFN` | 0344 / `checklists-panel.tsx` | NOT_RUN |
| D15 — Trip Budget liên kết M07, không sổ riêng | P0 | `OS-VZGE7G` | 0344 + `budget_savings.*` / `budget-panel.tsx` | NOT_RUN |
| D16 — Đa tiền tệ, không cộng sai thiếu FX | P0 | `OS-VZGE7G` | 0344 / tổng riêng từng `currency` | NOT_RUN |
| D17 — Liên kết/đồng bộ M05 Calendar Event | P0 | `OS-CCJYST` | 0344 + M05 `0320`/`0325` / `calendar-sync-panel.tsx` | NOT_RUN |
| D18 — Hai người cùng quản lý, chống xung đột | P0 | `OS-EB59PT` | 0341–0344 / merge field + 409 UI | NOT_RUN |
| D19 — Completed Activity không tự tạo Visit | P0 | `OS-CCJYST` | 0344 `activity_visit_links` / opt-in modal | NOT_RUN |
| D20 — Recap cơ bản & Travel Photobook M01 | P0 | `OS-CGM4VH` | 0345 / `recap-memories-panel.tsx` | NOT_RUN |
| D21 — Cảnh báo mạng/giữ nháp (P0), offline (P1) | P0/P1 | `OS-EB59PT` | `client.ts` giữ `commandId` & draft | NOT_RUN |
| D22 — Basic Export JSON (P0), PDF đẹp (P1) | P0/P1 | `OS-C8DPNT` | 0345 `portable_section` / `portability-trash-panel.tsx` | NOT_RUN |

## Đối chiếu P0-M04-01..08

| Nhóm P0 | Màn hình TP | UC | BR | AC | Task | Trạng thái |
| --- | --- | --- | --- | --- | --- | --- |
| P0-M04-01 — Trip lifecycle | TP-01..04, TP-18 | UC-01..03, UC-09 | BR-01..05, 07..11, 49 | AC-01..10, 31, 69 | `OS-W9TM7P`, `OS-N482QJ` | IN_PROGRESS |
| P0-M04-02 — Itinerary Activities | TP-05..08, TP-15 | UC-05..08, UC-15 | BR-12..20, 50..52 | AC-11..20, 48..49 | `OS-JJ5NRF` | NOT_STARTED |
| P0-M04-03 — Transport/Stay/Booking/Docs | TP-09..11 | UC-10..12 | BR-21..29, 53, 55, 58 | AC-25..34, 60 | `OS-TCXDJ6`, `OS-RB5MSZ` | NOT_STARTED |
| P0-M04-04 — Packing & Preparation | TP-12 | UC-13 | BR-30..35, 54 | AC-35..40 | `OS-Q8XNFN` | NOT_STARTED |
| P0-M04-05 — Cross-source links | TP-08, 13, 14, 17 | UC-14, 16..18 | BR-06, 36..48, 52, 56..57 | AC-21..22, 41..47, 50..54 | `OS-CCJYST`, `OS-VZGE7G`, `OS-CGM4VH` | NOT_STARTED |
| P0-M04-06 — Privacy & collaboration | TP-16 + toàn bộ | UC-04, UC-20 | BR-30..31, 41, 46, 58 | AC-23..24, 33, 56..61, 67, 70 | `OS-W9TM7P`, `OS-EB59PT`, `OS-RB5MSZ` | IN_PROGRESS |
| P0-M04-07 — Trip Recap & Export | TP-17, TP-18 | UC-17..18 | BR-42..48 | AC-50..54, 68 | `OS-CGM4VH`, `OS-C8DPNT` | NOT_STARTED |
| P0-M04-08 — Archive, Trash & Restore | TP-02, TP-18 | UC-19 | BR-03, 07, 48 | AC-07, 09, 55, 62..64 | `OS-C8DPNT` | NOT_STARTED |

## Đối chiếu TP-01..18

| Mã | Màn hình | Đường dẫn / Thành phần | Task | Trạng thái |
| --- | --- | --- | --- | --- |
| TP-01 | Travel Home | `/trips` — `overview/travel-home.tsx` | `OS-W9TM7P` | IN_PROGRESS |
| TP-02 | Trips Library | `/trips` — `overview/trips-library.tsx` | `OS-W9TM7P` | IN_PROGRESS |
| TP-03 | Create/Edit Trip | `/trips`, `/trips/[tripId]` — `trip/trip-editor.tsx` | `OS-W9TM7P`, `OS-N482QJ` | IN_PROGRESS |
| TP-04 | Trip Overview | `/trips/[tripId]` — `trip/trip-workspace.tsx` | `OS-W9TM7P` | IN_PROGRESS |
| TP-05 | Itinerary Planner | Tab `itinerary` — `itinerary/itinerary-planner.tsx` | `OS-JJ5NRF` | NOT_STARTED |
| TP-06 | Day Detail | Tab `itinerary` — `itinerary/day-detail.tsx` | `OS-JJ5NRF` | NOT_STARTED |
| TP-07 | Activity/Stop Editor | Modal/panel — `itinerary/activity-editor.tsx` | `OS-JJ5NRF` | NOT_STARTED |
| TP-08 | Place Picker (M03) | Modal/panel — `itinerary/place-picker.tsx` | `OS-JJ5NRF` | NOT_STARTED |
| TP-09 | Transport Planner | Tab `transport` — `logistics/transport-panel.tsx` | `OS-TCXDJ6` | NOT_STARTED |
| TP-10 | Accommodation Manager | Tab `stay` — `logistics/accommodation-panel.tsx` | `OS-TCXDJ6` | NOT_STARTED |
| TP-11 | Bookings & Documents | Tab `bookings` — `logistics/bookings-documents-panel.tsx` | `OS-TCXDJ6`, `OS-RB5MSZ` | NOT_STARTED |
| TP-12 | Packing & Checklists | Tab `checklist` — `preparation/checklists-panel.tsx` | `OS-Q8XNFN` | NOT_STARTED |
| TP-13 | Trip Budget (M07) | Tab `budget` — `preparation/budget-panel.tsx` | `OS-VZGE7G` | NOT_STARTED |
| TP-14 | Trip Calendar (M05) | Tab `calendar` — `preparation/calendar-sync-panel.tsx` | `OS-CCJYST` | NOT_STARTED |
| TP-15 | Trip Map & Route (external P0) | Tab `places` — `itinerary/route-stops.tsx` | `OS-JJ5NRF` | NOT_STARTED |
| TP-16 | Collaboration & Permissions | Tab `settings` — `trip/permissions-panel.tsx` | `OS-W9TM7P`, `OS-EB59PT` | IN_PROGRESS |
| TP-17 | Trip Memories & Recap | Tab `memories` — `memories/recap-memories-panel.tsx` | `OS-CGM4VH` | NOT_STARTED |
| TP-18 | Search, History & Archive | `/trips` + tab `settings` — `memories/portability-trash-panel.tsx` | `OS-W9TM7P`, `OS-C8DPNT` | IN_PROGRESS |

## Đối chiếu EX-M04-01..45 & BR-M04-01..58

Mọi quy tắc `BR-M04-01..58` và ngoại lệ `EX-M04-01..45` được gán trực tiếp theo miền:
- **Trip, ngày, điểm đến & reschedule (`BR-01..05, 07..11, 49`; `EX-01..07, 19, 39, 42`):** `OS-W9TM7P`, `OS-N482QJ` (0341).
- **Itinerary, timezone, Place Picker & chỉ đường (`BR-12..20, 50..52`; `EX-08..12, 15..16, 36..37, 41, 44`):** `OS-JJ5NRF` (0342).
- **Cộng tác, xung đột, thu hồi & mạng yếu (`BR-30..31`; `EX-13..14, 23, 32, 35, 38`):** `OS-EB59PT` (0341–0344).
- **Transport, Accommodation, Booking & Trip Documents (`BR-21..29, 53, 55, 58`; `EX-11, 19..22, 31, 40, 43`):** `OS-TCXDJ6`, `OS-RB5MSZ` (0343 + bucket `trip-documents`).
- **Checklists (`BR-30..35, 54`; `EX-23..24`):** `OS-Q8XNFN` (0344).
- **M03 Visit opt-in & M05 Calendar sync (`BR-06`; `EX-17..18, 27`):** `OS-CCJYST` (0344 + M05 0320/0325).
- **Budget & M07 Expenses (`BR-36..41, 57`; `EX-25..26`):** `OS-VZGE7G` (0344 + M07 0336).
- **Recap, Media M02, Diary & Travel Photobook M01 (`BR-42..48, 56`; `EX-28..30`):** `OS-CGM4VH` (0345).
- **Archive, Trash 30 ngày, Restore & Basic Export (`BR-03, 07, 48`; `EX-33..34, 45`):** `OS-C8DPNT` (0345).

## Đối chiếu UC-M04-01..20 & AC-M04-01..70 (Cập nhật kết quả sau từng mốc)

Toàn bộ `UC-M04-01..20` và `AC-M04-01..70` hiện ở trạng thái `NOT_RUN` (chờ chạy DB/E2E desktop/Pixel 7 thật ở từng milestone 08.01–08.06). Sẽ cập nhật từng dòng bằng chứng lệnh, file test và SHA cụ thể khi hoàn tất từng mốc.

- **UC-M04-01..04, 09 (`OS-W9TM7P`, `OS-N482QJ`):** `AC-M04-01..10, 31, 56..59, 69..70` — `IN_PROGRESS` (08.01).
- **UC-M04-05..08, 15, 20 (`OS-JJ5NRF`, `OS-EB59PT`):** `AC-M04-11..24, 48..49, 58, 61, 67` — `NOT_RUN` (08.02).
- **UC-M04-10..12 (`OS-TCXDJ6`, `OS-RB5MSZ`):** `AC-M04-25..34, 60, 70` — `NOT_RUN` (08.03).
- **UC-M04-13..14, 16 (`OS-Q8XNFN`, `OS-CCJYST`, `OS-VZGE7G`):** `AC-M04-21..22, 35..47` — `NOT_RUN` (08.04).
- **UC-M04-17..19 (`OS-CGM4VH`, `OS-C8DPNT`):** `AC-M04-09, 50..55, 62..64, 68` — `NOT_RUN` (08.05).
- **Desktop/Mobile Parity & 8 E2E §17.1 (`OS-PNGPKG`):** `AC-M04-65..66` — `NOT_RUN` (08.06).
