# Stage 08 · Travel & Trip Planner

**Trạng thái:** `IN_PROGRESS`
**Mốc nền:** `eb15b8f2b1926f9862d4847e7ce89b800aa726ce` (`docs(m03): close Stage 07 Food & Places`), đã xác minh `HEAD == origin/master`.
**Stage 07 bàn giao:** DONE (13/13 Knowns tasks done, 8/8 Stage 07 findings `VERIFIED_FIXED`, Quality #783 attempt 2 PASS trên `9eab128b1cd001df3629e6d45acee97c90c09b27`).
**Môi trường cục bộ:** Docker containers `db` (`55432`), `storage` (`55435`), `auth` (`55433`), `mail` (`55434`), `media-export-worker` đều `healthy`.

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
- **Trạng thái Git:** Đang commit & push mốc `08.01`.
