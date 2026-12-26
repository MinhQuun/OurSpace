# Stage 08 · Travel & Trip Planner

**Stage 08 DONE** · 26/12/2026 · 8/8 nhóm P0, 20/20 UC, 70/70 AC và 8/8 kịch bản §17.1 trên hai thiết bị. Knowns 12/12 task, 24/24 tiêu chí. Không còn lỗi chặn P0 hay finding M04 chờ xác minh.

**Source và SHA kiểm tra** · `937c402cb4f5780cbe0893ca0084665c2ff9b180` · [Quality #786 PASS](https://github.com/MinhQuun/OurSpace/actions/runs/51899962509). Mốc tổng kết 08.08 chỉ cập nhật hồ sơ và Knowns. Dùng `git log -1 --format=%H -- Docs/BuildReports/Stage-08-Travel-Trip-Planner.md` để xem commit báo cáo, không gán kết quả CI cho commit này.


**Mốc nền:** `eb15b8f2b1926f9862d4847e7ce89b800aa726ce` (`docs(m03): close Stage 07 Food & Places`), đã xác minh `HEAD == origin/master`.
**Stage 07 bàn giao:** DONE (13/13 Knowns tasks done, 8/8 Stage 07 findings `VERIFIED_FIXED`, Quality #783 attempt 2 PASS trên `9eab128b1cd001df3629e6d45acee97c90c09b27`).
**Môi trường bàn giao 08.01:** Docker containers `db` (`55432`), `storage` (`55435`), `auth` (`55433`), `mail` (`55434`), `media-export-worker` đều `healthy`.

## Kiểm kê ban đầu & Knowns tasks

- Đã đối chiếu M04 BRD trong `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md` khớp bản archive (SHA-256 `94531050bcaaf84467360b7f4617c73dfa13e9f7db38cc4bde7264686c3d5f7d`).
- Đã rà code và test tái sử dụng từ Stage 06/07:
  - `0336_food_places_trip_expense.sql` (`OS-4X0Z0A`): có `travel_planner.trips(id, title)`, `travel_planner.trip_stops`, `travel_planner.add_place_stop` và `budget_savings.expenses`/`expense_sources`. Giữ tương thích ngược 100% với `test_m03_trip_and_expense_references` và `e2e/food-places/trip-expense.spec.ts`.
  - `0301`, `0320`, `0325` (`OS-YA23YE`, `OS-MJG8JT`): hợp đồng M05 đã hỗ trợ `module='M04' AND kind='activity'`.
  - `0194`, `0198`: `media_library.media_usage_links` đã cho phép `consumer_module='M04'` (`trip`, `activity`, `trip_recap`).
  - `0263`, `0278`: Diary và Photobook create API sẵn sàng.
- Đã tạo 12 task Knowns (`OS-W9TM7P`, `OS-N482QJ`, `OS-JJ5NRF`, `OS-EB59PT`, `OS-TCXDJ6`, `OS-RB5MSZ`, `OS-Q8XNFN`, `OS-CCJYST`, `OS-VZGE7G`, `OS-CGM4VH`, `OS-C8DPNT`, `OS-PNGPKG`).
- Ma trận đối chiếu đầy đủ tại [Stage-08-P0-Gap-Audit.md](../ReviewFindings/Stage-08-P0-Gap-Audit.md).

## Nhật ký các mốc

### 08.01 · Trip Foundation, Lifecycle, Roles, Search, Duplicate & Reschedule (`OS-W9TM7P`, `OS-N482QJ`)

- **Migration:** `db/migrations/0341_travel_planner_trips_lifecycle.sql` (giữ tương thích ngược 100% với `0336` `INSERT INTO travel_planner.trips(id,title)`).
- **Code:** `src/modules/travel-planner/{model,model.test,service.server,client,travel.module.css}`, `src/modules/travel-planner/overview/trips-home-library.tsx`, `src/modules/travel-planner/trip/{trip-editor,trip-workspace,reschedule-dialog,permissions-panel}.tsx`, `src/server/travel-planner/{http.server,http.test}.ts`, `src/app/trips/page.tsx`, `src/app/trips/[tripId]/page.tsx`, `src/app/api/trips/route.ts`, nối link `/trips` ở `src/app/page.tsx` và `trips` ở `auth-runtime.server.ts`.
- **CI/Playwright:** Đã thêm `travel-planner/**/*.spec.ts` vào `playwright.media.config.ts` và bước `Run Travel and Trip Planner authenticated desktop and mobile E2E` vào `.github/workflows/quality.yml`.
- **Kết quả kiểm thử trước commit:**
  - `npx eslint ... --max-warnings 0`: PASS (0 lỗi, 0 cảnh báo).
  - `npm run typecheck`: PASS.
  - `npx vitest run src/modules/travel-planner src/server/travel-planner`: PASS `7/7` (2 tệp).
  - `python scripts/integration_db.py -k test_m04_trip_lifecycle_privacy_duplicate_and_reschedule -k test_m03_trip_and_expense_references`: PASS `2/2` trong `21,513s`.
  - `npm run build`: PASS (`133` routes).
  - `npx playwright test --config playwright.media.config.ts e2e/travel-planner/trips-lifecycle.spec.ts --project=desktop --project=mobile` trên DB synthetic mới `ourspace_m04_e2e_0801` (migrate chạy lặp 2 lần): PASS `2/2` (`desktop 1.5s`, `mobile 1.1s`, tổng `5.8s`).
- **Knowns:** `OS-W9TM7P` DONE, `OS-N482QJ` DONE (chờ Quality CI & review cuối ở 08.06).
- **Commit & Push đã xác minh:** `c795db1b2a84f5c01fe8c9be9cec092d268d1bac` (`feat(m04): add trip lifecycle, permissions and reschedule impact`, `Stage: 08.01`) đã push fast-forward lên `origin/master`; `git rev-parse HEAD == git ls-remote --heads origin master == c795db1b2a84f5c01fe8c9be9cec092d268d1bac`. Chưa dispatch full Quality ở mốc thường (sẽ chạy ở checkpoint lớn / 08.06).

### 08.02 · Itinerary Planner, Place Picker M03, TZ/DST, Directions & Collaboration (`OS-JJ5NRF`, `OS-EB59PT`)

- Đã kiểm tra migration `0342_travel_planner_itinerary_collaboration.sql`, giao diện TP-05 (Timeline/Planning/Unscheduled), TP-06 (Day Detail), TP-07 (Activity Editor), TP-08 (M03 Place Picker), TP-15 (Directions ngoài), và kiểm thử cộng tác 2 phiên A/B.

- Mốc 08.02 · D05–07, D09–10, D18, D21 · AC 11–20, 23–24, 48–49, 58, 61, 67. `GET /api/trips?view=itinerary|place_options`, `POST /api/trips` với các lệnh `activity.*`. Xử lý ID grant còn thiếu của luồng M03, tách tên Place khỏi tiêu đề Activity, so sánh theo trường và thứ tự, chặn ghi sau revoke, freeze và cancel. Không tự dời dịch vụ. Đồng bộ Event và dời giờ Activity theo Trip được nghiệm thu riêng cùng OS-CCJYST.
- Kiểm thử tại máy Windows · `npm run lint`, `npm run typecheck`, ESLint tập trung sau sửa test và `npm run build` PASS (133 routes, 9,47 s ngoài sandbox do junction bị chặn). `npm test` 382/382 trong 3,81 s, `npm run test:requirements` 18/18 trong 0,912 s.
- `python scripts/integration_db.py -k test_m04_ -k test_m03_trip_and_expense_references -k test_m05_add_to_calendar_atomically_links_each_authorized_source` đạt 5/5 trong 63,141 s. Mở rộng kiểm tra Place trong Trash và Space frozen, chạy `-k test_m04_activity -k test_m04_itinerary_frozen` đạt 2/2 trong 13,861 s, gồm một ca chạy lại. Lỗi từ chối dự kiến được assert trong unittest.
- Database synthetic mới `ourspace_m04_0802a` chạy migrate hai lượt (343 bản ghi), seed và provision. Sửa locator alert trùng bộ thông báo Next.js ở cả hai thiết bị, chạy lại DST 2/2. `npx playwright test --config playwright.media.config.ts e2e/travel-planner/ e2e/food-places/trip-expense.spec.ts --project=desktop --project=mobile` đạt 8/8 trong 16,3 s, M04 3+3 và M03 1+1, không skip.
- Tự rà soát · REV-0073 chờ review độc lập. 4/12 task Knowns hoàn thành theo phạm vi mốc. Chưa chạy Quality M04. Mốc kế tiếp 08.03 xử lý OS-TCXDJ6, OS-RB5MSZ, AC 25–34, 60, 70. Không dùng kết quả 08.01 để xác nhận Booking hoặc Calendar khi chưa có tích hợp thật.
- Commit source `694216215b94b489411d40452082fd22ccf42147` đã kiểm tra định dạng. Quét 7.107 blob lịch sử và 20 file staged bằng bộ quy tắc audit_repository, không phát hiện secret. Ba đường dẫn media lịch sử cần rà thủ công không thuộc diff.
- Đã push fast-forward và xác minh HEAD = origin/master `694216215b94b489411d40452082fd22ccf42147`. Quality chưa chạy trên SHA này.

### 08.03 · Chặng di chuyển, nơi ở, Booking và tài liệu

- D08, D11–13 · P0-M04-03/06 · AC 25–34, 60, 70 · OS-TCXDJ6 và OS-RB5MSZ. Migration 0343, TP-09–11 trong `logistics/`, `service.save`, `document.access`, `GET/POST /api/trips/documents`. Giữ nguyên giờ dịch vụ khi đổi lịch, ghi yêu cầu kiểm tra lại với nhà cung cấp. Mã và liên hệ chỉ người tạo đọc được.
- TECHNICAL_CHOICE · bucket riêng `trip-documents` ngoài M02. PDF kiểm tra cấu trúc cơ bản, PNG/JPEG giải mã bằng sharp, TXT UTF-8. Giới hạn mặc định 5 MiB theo TRIP_DOCUMENT_MAX_BYTES, ảnh tối đa 24 triệu pixel. Không coi kiểm tra định dạng là quét virus. Tệp chưa xác nhận ghi thành công không xuất hiện, retry cùng command dùng lại object. Không tự đặt hạn xóa file dở dang.
- Lỗi upload 503 do thiếu command receipt trước audit đã sửa trong transaction. Lỗi chủ tệp nhìn nhầm quyền Preview thành Download đã sửa. Quyền cấp cho B gắn với grant hiện tại, cấp lại quyền Trip không phục hồi quyền tài liệu cũ. Tự rà soát, chưa có review độc lập. Kiểm tra tổng hợp Recap và export tiếp tại 08.05.
- `npm run lint`, ESLint tập trung, `npm run typecheck`, `npm test` 383/383 (4,17 s), `npm run test:requirements` 18/18 (0,75 s), `npm run build` 134 routes (10,87 s). `python scripts/integration_db.py -k test_m04_ -k test_m03_trip_and_expense_references` 6/6 trong 52,545 s trước sửa cờ download.
- Database synthetic `ourspace_m04_0803c` chạy migrate hai lượt, 344 bản ghi, seed và provision. Playwright `logistics.spec.ts` 2/2 (8,3 s), sau đó `npx playwright test --config playwright.media.config.ts e2e/travel-planner/ --project=desktop --project=mobile` 8/8 (18,8 s), không skip. Có đổi timezone thiết bị, PDF thật tạo tại máy, kiểm tra mã riêng, metadata, search, quyền preview/download, bucket public và revoke/regrant.
- Sau sửa cờ download, `python scripts/integration_db.py -k test_m04_trip_document -k test_m04_logistics` 2/2 trong 16,115 s. OS-TCXDJ6 hoàn tất, OS-RB5MSZ AC2 chờ kiểm tra thêm Recap và export. 5/12 task done, REV-0073 còn chờ review. Chưa dispatch Quality. Tiếp theo 08.04a checklist và ngân sách.
- Source `550f412a204c0588e7a10988b824a6283328272a` đã đối chiếu format D.1.2 và kiểm tra 22 file staged, không phát hiện secret.
- Đã push fast-forward và xác minh HEAD = origin/master `550f412a204c0588e7a10988b824a6283328272a`. Quality chưa chạy trên SHA này.

### 08.04a · Checklist và ngân sách

- D14–16 · P0-M04-04/05 · AC 35–44 · OS-Q8XNFN done, OS-VZGE7G AC1 đạt, AC2 chờ thêm Visit. Migration 0344, TP-12/13, `/api/trips` view preparation. M07 lưu khoản tự trả đã xác nhận, thanh toán và phân bổ cá nhân. M04 chỉ giữ dự toán, nhóm theo ID khoản thực và tách currency. Tự rà soát, REV-0073 và OS-RB5MSZ AC2 còn mở.
- `npm run lint` (26,92 s), `npm run typecheck`, `npm test` 383/383 (3,77 s), `npm run test:requirements` 18/18 (1,411 s), `npm run build` 134 routes (9,40 s). `python scripts/integration_db.py -k test_m04_checklist` 1/1 trong 11,019 s. Checkpoint `python scripts/integration_db.py -k test_m04_ -k test_m03_trip_and_expense_references` 8/8 (70,727 s).
- `ourspace_m04_0804a` migrate hai lượt, 345 bản ghi, seed, provision. Playwright preparation.spec.ts 4/4 (12,3 s) và `npx playwright test --config playwright.media.config.ts e2e/travel-planner/ --project=desktop --project=mobile` 12/12, 25,9 s, không skip. A6+B4, tick độc lập, 10/10 vẫn Planning, sao chép về 0/10, hạn việc, phân công, khôi phục, tạo và gỡ liên kết chi riêng. 6/12 task done. Chưa dispatch Quality, tiếp theo 08.04b M03/M05.
- Source `ca310839bfc4400003aa5ad06cdb649402c269b5` đã đối chiếu format D.1.2 và kiểm tra 16 file staged, không phát hiện secret.
- Đã push fast-forward và xác minh HEAD = origin/master `ca310839bfc4400003aa5ad06cdb649402c269b5`. Quality chưa chạy trên SHA này.

### 08.04b · Visit, Calendar và đổi ngày

- D08, D16–17, D19 · P0-M04-02/05/06 · AC 06, 21–22, 31, 42, 45–47. OS-CCJYST và OS-VZGE7G done, tổng 8/12. 0345 dùng lại API M03/M05, gắn Visit có đồng ý hoặc dùng lại lượt cũ, tổng hợp M07 qua Visit. TP-14 và Lịch trình dùng chung SourceLinks. Dời giờ địa phương kiểm tra DST. Đồng bộ riêng từng Event, hiển thị lỗi và xung đột để thử lại hoặc chọn giờ, có ba lựa chọn hủy. REV-0074 về số Event riêng đã sửa, tự rà soát. Cùng REV-0073 chờ xác minh độc lập.
- `npm run lint`, ESLint mốc 0 cảnh báo, `npm run typecheck`, `npm test` 383/383 (4,56 s), `npm run test:requirements` 18/18 (1,418 s), `npm run build` 134 routes (11,78 s). `python scripts/integration_db.py -k test_m04_sources` 3/3 (40,736 s), gồm ép lỗi một Event, retry, gap/fold, ACL. Checkpoint `python scripts/integration_db.py -k test_m04_ -k test_m03_trip_and_expense_references -k test_m03_visits_history -k test_m05_source_schedule_sync -k test_m05_add_to_calendar -k test_m03_plan_cancel_dec05` 15/15 (159,847 s).
- Synthetic `ourspace_m04_0804c`, migrate 2 lượt, 346 bản ghi, seed và provision. Đã sửa fixture thiếu base và chọn nút hủy đúng thẻ Osaka. Playwright source-links.spec.ts 4/4 (11,4 s), `npx playwright test --config playwright.media.config.ts e2e/travel-planner/ --project=desktop --project=mobile` 16/16 (31,4 s), không skip. Quality chờ push. Tiếp theo OS-CGM4VH, OS-RB5MSZ AC2 và OS-C8DPNT, sau đó OS-PNGPKG.
- Trước commit, mở rộng lọc lịch sử cho cả truy vấn không truyền view và view cũ. Chạy lại `python scripts/integration_db.py -k test_m04_sources -k test_m04_trip_lifecycle` 4/4 (42,659 s), migrate hai lượt trên `ourspace_m04_0804d`, Playwright source-links.spec.ts 4/4 (11,3 s).
- Source `94f6120e9102635b1115892f5e5d5350f1869568` đã đối chiếu format D.1.2 và kiểm tra 21 file staged, không phát hiện secret.
- Đã push fast-forward và xác minh HEAD = origin/master `94f6120e9102635b1115892f5e5d5350f1869568`. [Quality #784](https://github.com/MinhQuun/OurSpace/actions/runs/51865446204) attempt 1, workflow_dispatch master qua ego-browser. Đã đối chiếu link commit đủ SHA. Kết quả ghi ở 08.05b.

### 08.05a · Kỷ niệm và Recap

- D20 · TP-17 · P0-M04-05/07 · AC 50–54. 0346, `/api/trips?view=recap`, `memory.*`, `memories/`. Chỉ đếm hoạt động đã xác nhận, lượt ghé theo Visit thật và địa điểm khác nhau, tách chi theo quyền. M01 tạo Diary và sách mẫu travel-memory cùng từng trang. Ảnh dùng usage link M02. Nhật ký và tên nơi đã ghé được chụp lại khi xác nhận, sách chung yêu cầu xác nhận và quyền nguồn. Không có nguồn M08 từ M04 trong phạm vi P0 này.
- Tự rà soát. Sửa biến trùng tên khi gỡ tệp. M02 từ chối từ khóa trống, đã bỏ tham số rỗng và hỗ trợ trang tiếp. Khóa ngoại memory_links dùng SET NULL để không chặn quy trình xóa sách của M01. `python scripts/integration_db.py -k test_m04_memories -k test_m04_sources_opt_in -k test_m02_media_usage_links -k test_m01_diary_photobook_snapshot -k test_m01_diary_snapshot_rejects -k test_m01_photobook_page_media_atomic` 6/6 (78,377 s), sau bổ sung xác minh purge M01 chạy lại `-k test_m04_memories` 1/1 (21,898 s). Kiểm tra bản Published, ACL, tạo sách chia sẻ khi có đồng ý, không xóa ảnh nguồn.
- `npm run lint` (27,52 s), ESLint tập trung 0 cảnh báo, `npm run typecheck`, `npm test` 383/383 (3,43 s), `npm run test:requirements` 18/18 (1,335 s), `npm run build` 134 routes (10,89 s). Playwright memories.spec.ts desktop/mobile 2/2 (9,5 s) với PNG tổng hợp tải qua M02, tạo Diary và sách, sửa viền ảnh trong Editor M01 và đối chiếu ảnh gốc cùng Recap. Không có mock trong luồng này.
- `ourspace_m04_0805c` mới, 347 migration chạy hai lượt, seed, provision. `npx playwright test --config playwright.media.config.ts e2e/travel-planner/ --project=desktop --project=mobile` 18/18 (37,7 s), không skip. OS-CGM4VH done, 9/12. OS-RB5MSZ còn kiểm thử tài liệu trong Recap/export tại 08.05b với OS-C8DPNT. REV-0073/74 chờ review. #784 đang chạy trên 08.04b.
- Source `c3f52e6d583da356d2d61fe2ea6df1b6b20544e3` đã đối chiếu format D.1.2 và kiểm tra 14 file staged, không phát hiện secret.
- Đã push fast-forward và xác minh HEAD = origin/master `c3f52e6d583da356d2d61fe2ea6df1b6b20544e3`. Quality chưa chạy trên SHA này.

### 08.05b · Khôi phục và bản xuất theo quyền

- Phạm vi OS-C8DPNT và OS-RB5MSZ, D22, TP-18. AC 09, 32–33, 55, 60, 62–64, 68, 70. Kiểm tra Archive, Cancel và Trash riêng, giữ nguồn độc lập, khôi phục riêng tư, thử mất nguồn và kiểm tra bản xuất sau thu hồi.
- [Quality #784 attempt 1](https://github.com/MinhQuun/OurSpace/actions/runs/51865446204/attempts/1) trên 08.04b, `94f6120e9102635b1115892f5e5d5350f1869568`. Job application FAIL, Photobook mobile `two authorized Photobook sessions sync durable edits and stop after revoke` vượt 300 s ở bước route layout. Nhóm Photobook 31 pass, 1 fail, 2 skip trong 9,4 phút. Bài kiểm tra cố ý thất bại trước đó trả đúng mã thoát. Bước Travel SKIPPED. PostgreSQL PASS 171/171 (1.137,029 s), verify FAIL.
- 0347, TP-18. `trip.trash` giữ danh sách con còn hoạt động và tham chiếu mà chủ thấy. M10 restore không cấp lại grant. Purge tách Event, Media và Expense, giữ dữ liệu nguồn, xếp khóa đối tượng riêng vào hàng dọn. Local chạy `python scripts/cleanup_trip_documents.py <database>` cho tối đa 100 mục, kiểm tra đọc lại trước khi xác nhận xóa. Bản xuất JSON qua `trip.export` và `export_download` kiểm tra lại tài khoản và quyền lúc tải, loại tài liệu, tệp gốc và mã. Bộ lọc mục tiêu chỉ dùng ref có quyền nếu có, không sinh dữ liệu từ module tương lai.
- `python scripts/integration_db.py -k test_m04_recovery -k test_m04_trip_document -k test_m04_trip_lifecycle -k test_m05_event_trash_restore -k test_m03_trip_and_expense_references` 5/5 (74,133 s). Sau sửa fixture Completed và cú pháp hàm lọc, DR dùng pg_dump -Fc và pg_restore --exit-on-error vào DB synthetic trống. Đối chiếu trực tiếp JSON hai tài khoản, version, khóa đối tượng và hash tài liệu, các ID nguồn, giữ riêng tư và thử mất Place. Dump DB không chứa bytes Storage.
- `ourspace_m04_0805f` mới, migrate hai lượt 348 bản ghi, seed và provision. `npm run lint`, `npm run typecheck`, `npm test` 383/383 (3,70 s), `npm run test:requirements` 18/18 (1,349 s), `npm run build` 134 routes (13,93 s). Playwright logistics và recovery desktop/mobile 4/4 (14,8 s) kiểm tra cả byte tệp thật trước/sau khôi phục, cleanup trên loopback, quyền URL và giới hạn dữ liệu JSON. `npx playwright test --config playwright.media.config.ts e2e/travel-planner/ --project=desktop --project=mobile` 20/20 (42,2 s), không skip.
- Tự rà soát, 9/12 done. OS-C8DPNT, OS-RB5MSZ in-review chờ Quality và review độc lập. REV-0073/74 chờ xác minh. Tiếp theo OS-PNGPKG, bổ sung chứng cứ Dream → Full, nhiều điểm đến, nhân bản và mất kết nối.
- Source `865cdc4f699f6829cc9f01ea929fcac3740e6b36` đã đối chiếu format D.1.2 và kiểm tra 18 file staged, không phát hiện secret.
- Đã xác minh push fast-forward `HEAD == origin/master == 865cdc4f699f6829cc9f01ea929fcac3740e6b36`.

### 08.06 · Nhân bản Trip đầy đủ, sắp xếp điểm đến, chặn ghi sau hủy/lưu trữ và 8 kịch bản §17.1

- **Migration:** `db/migrations/0348_travel_planner_duplicate_and_lifecycle_guards.sql` (không sửa `0341..0347`):
  - `travel_planner.duplicate_trip`: hỗ trợ tùy chọn `copyDestinations`, `copyItinerary` (tương thích ngược `copyDays`), `copyChecklists` (reset `is_done=false`, `assignee_id=NULL`, `due_date=NULL`, `related_id=NULL`, bỏ qua mục đã xóa mềm), `copyNotes`. Luôn khởi tạo bản sao `Private`, `planning`, `unknown` date, `status='planned'`, bỏ toàn bộ giờ/liên kết ngoài/participants trên Activity, loại trừ `services`, `documents`, `private_reference`, `activity_visit_links`, `event_source_links`, `expense_sources`, `media_usage_links` và `memory_links`, lọc `place_id` theo quyền hiện tại.
  - `travel_planner.reorder_destinations`: kiểm tra `version`, chặn khi `cancelled`/`is_archived`, kiểm tra danh sách UUID khác rỗng/phân biệt thuộc Trip, đánh lại `position` liên tục và nối tiếp phần còn lại.
  - Chặn `trip.save`, `trip.reschedule`, `destination.save`, `destination.delete`, `destination.reorder`, `day.save` với `40001` khi Trip `cancelled` hoặc `is_archived`; chặn `trip.status` khi `is_archived` (giữ idempotent replay cho lệnh đã ghi receipt).
- **UI:** thêm `src/modules/travel-planner/trip/duplicate-dialog.tsx`; nối vào `TripsHomeLibrary` và `TripWorkspace`; thêm nút sắp xếp `"Lên"`/`"Xuống"` điểm đến (`<ol>`), khóa nút/form sửa khi `cancelled` hoặc `is_archived` (vẫn cho mở lại Trip đã `cancelled` khi chưa lưu trữ).
- **Kiểm thử trước commit `08.06`:**
  - `npm run lint`: PASS (0 lỗi, 0 cảnh báo); ESLint tập trung sau sửa test: PASS.
  - `npm run typecheck`: PASS.
  - `npm test`: PASS `62/62` tệp, `383/383` ca (`5,40s`).
  - `npm run test:requirements`: PASS `18/18` (`1,172s`).
  - `python scripts/audit_repository.py`: PASS (`7.218` blobs lịch sử, `0` findings).
  - `npm run build`: PASS (`134/134` routes, `20s`).
  - `python scripts/integration_db.py -k test_m04_ -k test_m03_trip_and_expense_references -k test_m05_source_schedule_sync -k test_m05_add_to_calendar`: PASS `16/16` (`255,209s`).
  - DB synthetic mới `ourspace_m04_0806b`: migrate 2 lượt (`349` bản ghi), seed, provision runtime, Storage `trip-documents`.
  - Sau khi bổ sung `pg_advisory_xact_lock` trước bước kiểm tra `command_receipts` ở guard `0348`: `python scripts/integration_db.py -k test_m04_trip_lifecycle -k test_m04_dream_to_full_plan` PASS `2/2`; lượt chạy liền mạch Playwright E2E `e2e/travel-planner/ e2e/food-places/trip-expense.spec.ts e2e/couple-calendar/source-links.spec.ts --project=desktop --project=mobile`: PASS **`32/32` (`1,3m`)**, `0` fail, `0` skip (gồm `22` ca M04 + `2` ca M03 + `8` ca M05 trên Desktop Chrome & Pixel 7).
- **Commit & Push đã xác minh:** `6157f63694415b4c0cc0189e484c99ca1da737e9` (`feat(m04): add duplicate options, destination ordering and full P0 E2E`, `Stage: 08.06`) đã kiểm tra format D.1.2 và push fast-forward; `git rev-parse HEAD == git ls-remote --heads origin master == 6157f63694415b4c0cc0189e484c99ca1da737e9`.
- **Review độc lập (`M04 Independent Reviewer`, subagent `research`, chỉ đọc trên `eb15b8f2..6157f636`):** **`ACCEPT`** — `0 CRITICAL`, `0 HIGH`, `0` lỗi P0 chặn nghiệm thu. Cả **`REV-0073`** và **`REV-0074`** đều được xác minh **`VERIFIED_FIXED`**. Ghi nhận 2 lưu ý `MEDIUM` và 5 lưu ý `LOW` không chặn gate tại [Hồ sơ ngày 26/12](../ReviewFindings/History/2026-12-26.md).
- **Knowns:** `OS-RB5MSZ` `done`, `OS-C8DPNT` `done` (`11/12` task Stage 08 `done`); `OS-PNGPKG` check AC1 (`in-progress`, chờ exact-SHA `Quality gates` CI cho AC2).
- Checkpoint tài liệu `5fa04b685b6c1a1e48225545bd8f78df3dd9bda9`. [Quality #785 attempt 1](https://github.com/MinhQuun/OurSpace/actions/runs/51895791637/attempts/1) xác minh qua SHA checkout của application. PostgreSQL PASS 174/174 trong 1.179,036 s, thêm 3/3 trong 7,009 s. Photobook 32 pass. Application FAIL tại Travel (20 pass, 2 fail trên Pixel 7, 0 skip, 1,1 phút), verify FAIL.

### 08.07 · Sửa hai lỗi mobile của #785

- OS-PNGPKG, D03, D07, D18, D21. AC 05, 15, 23–24, 61, 65–67, 69. Phạm vi gồm thứ tự sau khi A/B ghi đồng thời, biểu mẫu điểm đến và ngày khi phản hồi chậm, mất mạng và xung đột phiên bản.
- `itinerary-collaboration.spec.ts` trước đây coi A luôn ghi trước B. Đối chiếu ID trả về của cả hai lệnh với thứ tự đã lưu, yêu cầu một reorder thành công và một 409, kiểm tra chính xác thứ tự đảo trong API và UI, rồi kiểm tra cả hai sau khi bấm Lên.
- `TripWorkspace` trước đây cho gửi tiếp với version cũ ngay sau POST do `loadTrip` chỉ lên lịch tải lại. Giữ khóa từ lúc gửi đến khi nhận detail mới. Chỉ xóa bản nhập sau khi ghi thành công. Bài mới giữ GET thật sau lần thêm Osaka, đã tái hiện nút còn mở trên mã cũ. Kiểm tra 409 thật qua một lệnh độc lập, không mất bản nhập khi lưu thất bại và thử lại sau khi có mạng. Giới hạn locator của cảnh báo trong main để loại phần thông báo điều hướng của Next.js.
- `npm run lint` 0 lỗi và cảnh báo, `npm run typecheck` đạt, `npm test` 383/383 trong 62 tệp (5,19 s), `npm run test:requirements` 18/18 (1,987 s), `npm run build` 134/134 route (15,51 s).
- `npx playwright test --config playwright.media.config.ts e2e/travel-planner/itinerary-collaboration.spec.ts e2e/travel-planner/trips-lifecycle.spec.ts --project=mobile --grep="Itinerary supports|Quick Dream|Destination and day forms" --repeat-each=4 --max-failures=1` 12/12 (40,1 s). Đối chiếu created_at trên DB thử `ourspace_m04_0807a` gồm cả lượt đầu chạy riêng, ghi nhận một Trip có Walk 1 trước Walk 0 và bốn Trip theo thứ tự ngược lại.
- Tạo mới `ourspace_m04_0807final`, migrate hai lượt (349 bản ghi), seed và provision runtime. `npx playwright test --config playwright.media.config.ts e2e/travel-planner/ e2e/food-places/trip-expense.spec.ts e2e/couple-calendar/source-links.spec.ts --project=desktop --project=mobile` đạt 34/34 (1,3 phút), 0 fail, 0 skip. Mỗi thiết bị chạy 12 M04, 1 M03 và 4 M05. Tự rà soát diff 08.07 và kiểm tra lại lưu ý 5 của review độc lập 08.06. OS-PNGPKG AC2 chờ Quality.
- `python scripts/integration_db.py -k test_m04_ -k test_m03_trip_and_expense_references -k test_m05_source_schedule_sync -k test_m05_add_to_calendar` 16/16 (255,236 s), 0 fail và 0 skip.
- Source `937c402cb4f5780cbe0893ca0084665c2ff9b180` đã đối chiếu format D.1.2 và kiểm tra 11 file staged, không phát hiện secret.
- Đã push fast-forward và xác minh HEAD = origin/master `937c402cb4f5780cbe0893ca0084665c2ff9b180`. Tại thời điểm push chưa chạy Quality.
- [Quality #786 attempt 1](https://github.com/MinhQuun/OurSpace/actions/runs/51899962509/attempts/1) đã dispatch thủ công bằng ego-browser trên master. SHA `937c402cb4f5780cbe0893ca0084665c2ff9b180` khớp cả liên kết commit của run và truy vấn workflow_dispatch theo SHA. Kết quả bên dưới.

### Gate cuối 08.07

[Quality #786](https://github.com/MinhQuun/OurSpace/actions/runs/51899962509) lần 1 **PASS**, 16 phút 7 giây, `master` tại `937c402cb4f5780cbe0893ca0084665c2ff9b180`. Đã đối chiếu SHA trong log checkout của cả application và postgres. Không sử dụng kết quả trên #784 hoặc #785 để xác nhận bản sửa.

| Job | Kết quả | Bằng chứng |
| --- | --- | --- |
| [application](https://github.com/MinhQuun/OurSpace/actions/runs/51899962509/job/160460917058) | PASS 41/41 bước · 15 phút 56 giây | Lint, typecheck, 383 unit, 18 requirements, audit, build 134 route. Bước 29 chạy `npx playwright test --config playwright.media.config.ts e2e/travel-planner/ --project=desktop --project=mobile`, 24/24 (44,5 s), 0 fail và 0 skip. |
| [postgres](https://github.com/MinhQuun/OurSpace/actions/runs/51899962509/job/160460917331) | PASS 15/15 bước · 14 phút 59 giây | Migrate và seed. `npm run test:db` 174/174 trong 850,671 s, trong đó 13 ca M04. Thêm 3/3 giao dịch Secret Surprise (4,811 s). Không chạy trùng toàn bộ test:db local theo chỉ dẫn tối ưu thời gian, đã kiểm tra riêng 16 ca liên quan local. |
| [verify](https://github.com/MinhQuun/OurSpace/actions/runs/51899962509/job/160466358265) | PASS 3/3 bước | Hai điều kiện kiểm tra application và postgres đều trả success. |

- M01 Photobook 32 pass, 2 skip là hai bản desktop và mobile của bài thử truyền mã lỗi. Bước riêng chạy có chủ đích, xác nhận runner trả mã khác 0. Không bỏ bài Travel.
- `python scripts/audit_repository.py` local 7.243 blob trước commit, 0 phát hiện. Quét theo lô cả lịch sử và index trước commit 7.254 blob, 0 phát hiện. Ba mục nhị phân cần xem thủ công đều là tài liệu tham chiếu lịch sử không thay đổi ở mốc này. CI quét lịch sử checkout, 0 phát hiện.
- Cảnh báo phụ thuộc ngoài phạm vi sửa M04. Log npm ci trên toàn bộ cây phụ thuộc báo 1 low, 1 moderate, 1 critical. `npm audit --omit=dev --audit-level=high` đạt ngưỡng của workflow và báo 1 moderate ở semver. Không thay dependency hay hạ ngưỡng kiểm tra.
- Review độc lập ACCEPT ở `6157f636`, REV-0073 và REV-0074 VERIFIED_FIXED. Phần thay đổi 08.07 đã tự rà soát và kiểm thử lại. Xem [hồ sơ](../ReviewFindings/History/2026-12-26.md) và [đối chiếu 20 UC, 70 AC, 8 kịch bản](../ReviewFindings/Stage-08-P0-Gap-Audit.md).

### 08.08 · Tổng kết

- Đối chiếu lại 12 task Stage08 qua Knowns, bao gồm lịch sử. OS-PNGPKG đã đóng sau khi kiểm tra từng job. Tổng 24/24 tiêu chí, không còn task Stage 08 mở. Không tạo thêm task trùng hai ca mobile.
- [Ma trận nghiệm thu](../ReviewFindings/Stage-08-P0-Gap-Audit.md) ghi kết quả 20 UC và 70 AC, 22 quyết định, 18 màn hình, phạm vi BR/EX và bằng chứng 8 kịch bản. Không có phụ thuộc chặn P0. M07 dùng giao dịch thực trong DB synthetic, đa tiền tệ tách theo đơn vị. Không giả lập Goal M06 hoặc nội dung M08.
- Dừng tại Stage 08. Không triển khai production.
