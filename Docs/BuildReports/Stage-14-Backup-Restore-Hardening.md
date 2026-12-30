# Stage 14 · Sao lưu, phục hồi và kiểm thử M01–M10

**`DONE` · 30/12/2026** · [Chính sách PO V1.0](<../PO_V1_POLICY_DECISIONS_APPROVED.md>) · [Release](Stage-14-Release-Report.md) · [Audit](../ReviewFindings/Stage-14-P0-Gap-Audit.md) · [Kiểm thử nguồn](Stage-14-AC-Traceability.csv)

## Bàn giao và kế hoạch

HEAD, origin/master và git ls-remote cùng `5fdb2f4171e92fcfccdac7ae756efb121723eb0b` khi bắt đầu. Ba thay đổi sau 98863d89 gồm baseline SQL thay 431 migration, chuyển cấu hình sang config và sửa seed. Quality #810 chỉ áp dụng cho 6d67fe34. Không chạm DB, Storage, auth và worker local đang chạy. Không sử dụng timer cũ OS-W9FQ84 của phiên khác.

| Mốc | Knowns | Điều kiện |
|---|---|---|
| 14.01 | OS-HXS2VJ, OS-JJSD17, OS-X1KFKD | Kiểm nguồn, ma trận, đánh giá M03, xác định thiếu sót trên SHA mới |
| 14.02 | OS-QE4Q1Q, OS-3M0F2H | Tách xác minh khỏi hoàn thành, kiểm duyệt hai người, phục hồi thật với đối soát |
| 14.03 | OS-8PR5DA, OS-X1KFKD | Quyết định Trash, kiểm quyền, bảo mật, hiệu năng và khả năng tiếp cận |
| 14.04 | OS-X1KFKD, OS-JJSD17 | Bằng chứng hai nền tảng, đối chiếu Quality, review và kết luận |

## 14.01 · Kiểm kê

Windows, Node 20.20.2, Python 3.11, Docker PostgreSQL 17 Alpine. Mốc 5fdb2f41, thời gian thực đo gồm khởi động lệnh.

| Lệnh | Phạm vi | Kết quả | Giây |
|---|---|---|---:|
| node scripts/check_quality.mjs | 8 worker, 20 gate, 242 cặp project/test media và 1 probe | PASS | 12,10 |
| npm run lint | ESLint | PASS | 34,82 |
| npm run typecheck | next typegen và tsc | PASS | 5,45 |
| npm test | 73 file | 426 PASS | 6,30 |
| npm run test:requirements | Python | 25 PASS | 2,22 |
| npm run test:recovery:artifact | File, manifest | 5 PASS | 0,76 |

[Quality #811](https://github.com/MinhQuun/OurSpace/actions/runs/52698714489) · master · attempt 1 · workflow_dispatch. static-checks PASS. quality_postgres.partition(discover()) cho 77 + 57 + 71 + 73 = 278 ID duy nhất của integration_db và ba bộ M08/M09. Mỗi shard loại trùng và báo lỗi khi skip. Kiểm đủ bốn shard trước khi dùng kết quả thay full DB local.

Recovery module trong Quality gồm test:m01:recovery với fixture Media M02, test:m05:recovery, test:m08:recovery, test:m09:recovery và test:m10:recovery. e2e-content chạy M01/03/04, e2e-business chạy M05–09, e2e-security chạy database, auth và auth-http. Cần bổ sung luồng M02, desktop/mobile liên module, E2E-30/31/34/35/40, kiểm worker và test phục hồi lỗi. Không dùng số test Playwright làm số E2E §4.

PostgreSQL 17.11 không mạng, cluster temporaire Docker riêng, tên và ID đã đối chiếu trước khi dọn. 2/2 PASS trong 34,292 giây với places_integration.PlacesIntegrationTests.test_m03_overview_orders_before_limiting_in_viewer_calendar và integration_db.M10StorageExportBackupTests. Test M10 cũ xác nhận trạng thái completed ngay khi kiểm manifest nên tái hiện REV-0114. Các lỗi quyền và hash trong nhánh từ chối đều được chờ đợi. Không tính đây là thực thi restore.

14.01 · PUSHED, HEAD khớp origin/master · `3b3fcb3703f3cdf2ebdf72bb4881750bfdf07ebc` · OS-HXS2VJ done. Ma trận và 27/27 requirements PASS (1,745 giây), lint 58,95 giây, typecheck 9,73 giây. npm test có một lượt lỗi 1/422 và thiếu một file, chưa xác định nguyên nhân. Kiểm lại --maxWorkers=4 đạt 426/426 (12,81 giây), mặc định 426/426 (9,08 giây), không SKIP. Quét 27 tệp staged sạch. git diff --cached --check báo dòng trống cuối sáu task MCP, kiểm riêng nhóm này với -blank-at-eof theo tiền lệ 04.148. Không sửa file Knowns. review_m03 ACCEPT, REV-0114 OPEN. #811 trên 5fdb2f41 đã đạt cả bốn shard, chờ E2E. Mốc tiếp theo kiểm hồi quy phục hồi cá nhân.

### Quality #811 · 5fdb2f41

GitHub xác nhận SHA đầy đủ ở đầu báo cáo, attempt 1 đạt 9/9 trong 12m17s. Không có step SKIP. static-checks 2m14s, postgres-1..4 lần lượt 77/57/71/73 PASS (unittest 464,871/376,761/447,833/250,835 giây), e2e-content 12m06s, e2e-business 11m29s, e2e-security 6m47s, verify 4s. Playwright ghi nhận content 4+32+10+2+2+40+24, business 42+12+72+8, security 73. Đã kiểm job, log và URL. Không mở rộng kết quả sang SHA 14.01 hoặc 14.02.

## 14.02

OS-QE4Q1Q · REV-0114 · M10 D31, AC-M10-78. PostgreSQL 17.11 tạm, không mạng, integration_db.M10StorageExportBackupTests FAIL 9,987 giây trước sửa (completed, đã xác minh, có completed_at). Sau 0001 PASS 17,184 giây (pending, đã xác minh, completed_at NULL), thử lại cùng command, partner bị từ chối, shared/full yêu cầu hai bên và từ chối manifest hỏng. Thử baseline trống + seed + migrate hai lần 9,58 giây, history có đúng hai bản. Không sửa baseline.

Build bị sandbox từ chối junction, lần ngoài sandbox với 27 worker lỗi native. CIRCLE_NODE_TOTAL=5 npm run build với bốn worker đạt 182 trang, 17,49 giây. Chạy Playwright storage-backup.spec.ts với auth.config.ts trên DB mới, chỉ đổi đường dẫn tệp tạm, cổng (ứng dụng 34142, DB loopback động), URL dịch vụ ngoài trỏ loopback không hoạt động. Chromium desktop 2,4 giây, Pixel 7 1,5 giây, WebKit iPhone 14 5,4 giây, 3/3 PASS trong 17 giây sau khi chỉnh nhãn. review_recovery ACCEPT. Không xác nhận đã thực thi phục hồi.

Lệnh audit_repository.py local bị gián đoạn khi gọi git cat-file sau 644 giây. Đọc lại toàn bộ qua git cat-file --batch với cùng inspect và sensitive_filename đạt 8.894 blob, 0 phát hiện trong 32,86 giây, ba tệp nhị phân cần xét thủ công theo công cụ. CI #811 chạy lệnh chuẩn PASS.

14.02 · PUSHED, HEAD khớp origin/master · `87eb3f62dfe34f3735f935d3a652b8c63cb63d37` · OS-QE4Q1Q done, REV-0114 VERIFIED_FIXED, review_recovery ACCEPT. PASS npm run lint 54,82 giây, npm run typecheck 8,41 giây, npm test -- --maxWorkers=4 426/426 trong 14,12 giây, npm run test:requirements 27/27 trong 3,13 giây và npm run test:recovery:artifact 5/5 trong 1,03 giây. Không SKIP. git diff --check và quét 14 tệp staged sạch. Quality chưa chạy trên 14.02, kiểm lại ở mốc tích hợp. Tiếp theo OS-8PR5DA.

## 14.03

OS-8PR5DA · OP-01 · P0-M10-07, AC-M10-74/75, AC-M02-53. Theo quyết định PO ngày 30/12, xóa thường đưa vào Thùng rác, hết hạn chỉ ẩn mục đủ điều kiện sau xác nhận. Migration 0002 giữ trạng thái trashed và đánh dấu hidden_at. Không phát sự kiện xóa vật lý, không xóa tài liệu chuyến đi, album, thành viên hoặc lịch sử. Route cũ và trường purged giữ tên tương thích. Runtime mất quyền gọi ba hàm purge cũ, gồm cả M08. Chức năng phục hồi và thời hạn tối thiểu 720 giờ giữ nguyên. Không đổi cleanup artifact export, không áp dụng cho xóa tài khoản, không ghi nhận full purge E2E-34.

review_policy yêu cầu chỉnh phạm vi batch, nội dung M01/M04/M05 và audit M06, sau sửa ACCEPT. Batch xác nhận tối đa 100 ID cụ thể thuộc danh sách hiển thị và kiểm lại điều kiện ở DB. M06 ghi trash.item.hide cả receipt và audit. 4/4 PostgreSQL 17.11 PASS trong 51,22 giây gồm test_trash_retention_boundary_and_manifest_guard, test_m06_hide_keeps_history_and_denies_detail_and_restore, test_rev0102_frozen_m01_m05_and_partner_contribution_retention và M10StorageExportBackupTests. Tiền kiểm M06 có thêm test_m06_recovery_search_insights_export_and_restore. Migration replay từ seed thành công, history 0000–0002. Build 4 worker 182/182 trang trong 15,56 giây.

Playwright với PostgreSQL và Supabase Storage mới, cổng loopback riêng. Đổi đường dẫn import và cổng trên bản sao test tạm sau lỗi resolve catalog ở lần đầu. 12 lượt cho 6 ca desktop/Pixel 7, process trả 0 trong 38,28 giây. M01 photobook.spec.ts kiểm archive/trash/restore, M02 albums/library.spec.ts kiểm album cũ và retry khi mất phản hồi, M04 recovery.spec.ts kiểm tài liệu còn tồn tại và không lên lịch cleanup, M06 recovery.spec.ts kiểm Search, Insights, Export, BG-13 và S08. Không dùng kết quả này thay chứng cứ 40 E2E.

Pre-commit gate trên working tree 14.03 (tổng 98,46 giây, 0 SKIP): `git diff --check` PASS, `node scripts/check_quality.mjs` PASS (18,84 giây, 8 worker, 20 gate, 242 cặp project/test media + 1 probe), `npm run lint` PASS (55,01 giây), `npm run typecheck` PASS (8,15 giây), `npm test -- --maxWorkers=4` PASS (12,64 giây, 73 file / 426 test), `npm run test:requirements` PASS (2,78 giây, 27/27 trong 1,495 giây), `npm run test:recovery:artifact` PASS (0,81 giây, 5/5).

14.03 · PUSHED, HEAD khớp origin/master · `11b0e2761d647f379227f9c0f26a928fc5e5884d` · OS-8PR5DA done, review_policy ACCEPT. Quét 24 tệp staged sạch (0 phát hiện, 0 nhị phân). `git diff --cached --check` sạch (kiểm `.knowns/` với `-blank-at-eof`). Quality chưa chạy trên 14.03, sẽ chạy ở mốc tổng hợp cuối. Tiếp theo OS-3M0F2H (diễn tập backup/restore toàn hệ thống).

## 14.04 · Diễn tập backup/restore toàn hệ thống & vá `REV-0115`

- `test:m05:recovery` PASS (203 bảng) trước nhịp Docker Desktop khởi động lại làm các container `ourspace-local-*` dừng gọn (`Exited 0`); `m08/m09/m10` bị ngắt kết nối giữa chừng và không tự khởi động lại hạ tầng mặc định. Bộ chuẩn `m01/05/08/09/10` sẽ được xác minh lại trên SHA nguồn cuối ở Quality CI 9/9.
- Tạo `scripts/stage14_system_recovery_drill.mjs` dựng hoàn toàn Docker network + PostgreSQL 17 + Storage DB/API tạm riêng biệt (nhãn `ourspace.stage14.run=<runId>`, cổng loopback động, không chạm `ourspace-local-*`).
- Phát hiện và vá **`REV-0115` (HIGH)** qua migration `db/migrations/0003_preserve_pre_disconnect_settlements.sql` (không sửa baseline `0000`): `budget_savings.settlement_visible` truyền `COALESCE(s.decided_at, s.created_at)` thay vì `NULL` cho `reconciliation_open()` khi `s.expense_id IS NULL`, tránh ẩn khoản tất toán FX đã xác nhận trước Disconnect trong cửa sổ 30 ngày.
- Diễn tập sau gia cố (`runId: ce7c4b13b01f`): **PASS** trong 20,54 giây (backup 932ms, restore 2.662ms, reconcile 121ms, dump 3.753.355 byte, envelope 5.035.150 byte, 6 object Storage / 521 byte thuộc 3 lớp `binary_objects` + `trip_documents` + `media_export_artifacts`, 203 bảng, 4 migration `0000..0003`, ghi đồng thời loại khỏi snapshot, 7/7 failure drills PASS, 10/10 bất biến PASS). Không tự cam kết RPO/RTO hay retention SLA production.
  - 7/7 failure drills: envelope bị sửa/sai key, thiếu asset manifest, SHA-256 hỏng, checksum schema không tương thích, journal đối soát bị sửa bị dừng, `pg_restore --single-transaction` rollback sạch khi dump bị cắt cụt (0 bảng rác), xóa thật cả 3 lớp object xác nhận 404 rồi khôi phục sang container Storage đích mới + kiểm lại SHA-256.
  - 10/10 bất biến: không hồi sinh ACL & cách ly C, Published/Seal/Paused bất biến (0 dòng), worker idempotent (0 trùng Letter/Surprise/Notification/Event ảo; M03 `plan.schedule` replay giữ 3 Event tổng / 2 hoạt động), **E2E-35** FX `JPY = 0 settled` & `VND = ±50.500` cho cả A/B + replay cùng `command_id`, **E2E-40** recurring candidate giữ `pending`, **E2E-38** export lọc đúng sau revoke & Disconnect, **E2E-39** bản sao Shared Copy độc lập với original, Trash ≥720h + mục ẩn OP-01 (`0002`), M02 export TTL 24h + crash/orphan/lease reclaim không đếm tiến độ hai lần, `restore_jobs` giữ `approved`.
- Regression PostgreSQL cô lập: `task-242` PASS 5/5 (34,319s) gồm `test_rev0115_pre_disconnect_fx_settlement_preserved`, `test_m07_outstanding_and_frozen_cutoff`, `test_rev0104_m07_space_scoped_balances_and_finalize_closed_space`, `CT-01..08`; `task-281` chạy lại bản gia cố biên `REV-0115` PASS 1/1 (8,031s: gồm non-member C, `decided_at >= initiated_at`, `state = 'closed'`, tài khoản đối tác đã xóa OP-03).
- Pre-commit gate trên working tree `14.04`: `check_quality.mjs` PASS (19,54s), `typecheck` PASS (7,92s), `npm test -- --maxWorkers=4` PASS (12,03s, 73 file / 426 test), `test:requirements` PASS (3,28s, 27/27 trong 1,878s), `test:recovery:artifact` PASS (0,92s, 5/5), `eslint scripts/stage14_system_recovery_drill.mjs --max-warnings 0` PASS sau khi bỏ 2 biến thừa (`TGT_EXPORT_BUCKET`, `goalId`). `review_recovery_s14` **`ACCEPT`** (0 CRITICAL/HIGH). `OS-3M0F2H` done.

14.04 · PUSHED, HEAD khớp origin/master · `7f30afd9ebc3cf19294d49000211eea05e5b9738` · Quét 10 tệp staged sạch (0 phát hiện, 0 nhị phân). `git diff --cached --check` sạch. Quality chưa chạy trên `14.04`, sẽ chạy trên SHA nguồn cuối ở Milestone 5.

## 14.05 · Hardening, hiệu năng, A11y, M02 E2E & Cross-Module (`REV-0116`)

- `npm audit --omit=dev --audit-level=high`: **PASS** (exit 0, 6,21s; 1 cảnh báo `moderate` ở `semver` ReDoS `GHSA-rfgr-cjwv-66j6`, 0 `high`/`critical`).
- Quét secrets toàn lịch sử Git bằng `git cat-file --batch` (`task-323`): **PASS** (30,82s; 8.942 blobs, 0 findings; 3 tệp nhị phân thủ công cũ trong archive).
- `test:m02:rss` & `test:m02:rss:synthetic`: **`ENVIRONMENT_BLOCKED`** trên máy Windows hiện tại vì RAM trống ~653–702 MiB thấp hơn ngưỡng an toàn 1,4 / 1,8 GB trong test (không nới guard). Tham chiếu số đo RSS trước đó tại `04.145` và `OS-VA3EQ0` (Stage 15).
- Production build 4 worker (`CIRCLE_NODE_TOTAL=5 npm run build`): **PASS** (182/182 routes, 19,86s). Sau bản vá `REV-0116`, build lại PASS (182/182 routes).
- Runner cô lập `scripts/run_stage14_e2e.mjs` (Docker network + PostgreSQL 17 + Storage tạm riêng biệt, cổng loopback động, không chạm `ourspace-local-*`):
  - `e2e/cross-module/` (`config/playwright/stage14.config.ts`): **8/8 PASS** (16,2s, 0 SKIP) trên cả `Desktop Chrome` và `Pixel 7`.
    - Hardening: từ chối truy cập chưa xác thực (401/403/405) trên 12 API đại diện M01–M10, cookie flags, XSS title render dạng text thuần (không thực thi script), SQLi parameterized không lỗi 500, thu hồi phiên trả 401/403 ngay, `/api/health` không lộ secrets.
    - A11y & hiệu năng (13 route M01–M10, `prefers-reduced-motion: reduce`, 0 button không nhãn, 0 tràn ngang kể cả zoom font 125% ở `/account` và `/media`, Tab focus di chuyển hợp lệ):
      - SSR Desktop (ms): `/` 56, `/photobooks` 50, `/media` 59, `/places` 65, `/trips` 37, `/calendar` 27, `/bucket-list` 25, `/budget-savings` 45, `/special-moments` 22, `/interactions` 24, `/account` 22, `/account/trash` 27, `/account/backup` 24.
      - SSR Mobile Pixel 7 (ms): `/` 32, `/photobooks` 52, `/media` 62, `/places` 57, `/trips` 39, `/calendar` 26, `/bucket-list` 29, `/budget-savings` 43, `/special-moments` 26, `/interactions` 24, `/account` 22, `/account/trash` 23, `/account/backup` 22.
    - `E2E-31`: thao tác tạo/đọc/từ chối xuyên 10/10 module M01–M10 trên cả desktop và mobile; tài khoản C ngoài Space thấy 0 trên mọi bộ đếm M01–M09.
    - `E2E-34` (phạm vi kỹ thuật giới hạn): xác minh bất biến Seal/`unlock_at`, consent và thu hồi quyền `EXECUTE` của `ourspace_runtime` với 3 hàm purge vật lý (`0002`); phần full physical purge & hủy đơn phương giữ **`POLICY_BLOCKED: OP-01/OP-02`**.
  - `e2e/media-library/` (18 spec, HTTP API + desktop + Pixel 7 = **63 ca**): lượt chạy đầy đủ `task-346` đạt **62/63 PASS** (5,2 phút, 0 SKIP); ca duy nhất lỗi `[desktop] image-editor.spec.ts` phát hiện **race condition thật `REV-0116` (MEDIUM)** trong `src/modules/media-library/features/media/viewer/image-editor.tsx` (`loadVariant` không hủy fetch cũ khi bấm `"Xem bản gốc"` / chuyển bản / unmount). Tái hiện xác nhận 2/2 FAIL ở `task-360` trước sửa.
  - Sau vá bằng `variantRequestId` + `variantAbort` (`AbortController`) và rebuild (`task-376`): `image-editor.spec.ts` đạt **2/2 PASS** (desktop 4,9s, mobile 3,0s, tổng 11,9s). Tổng hợp M02 E2E = **63/63 PASS** (62/63 lượt đầy đủ + `image-editor` 2/2 sau sửa trên build mới).

## 14.06 · Ma trận nghiệm thu (source `991db11a`)

- Đã điền và kiểm tra 4 CSV trên `SOURCE_SHA = 991db11a4b29f87b7d44a55a7eae4451e8b6c24e` (`14.06` PUSHED `97380571ca4e2e32216435a697304aea7ce37eb9`, `OS-X1KFKD` `done`):
  - `Stage-14-AC-Traceability.csv` (763): Desktop `760 PASS / 3 BLOCKED`, Mobile `760 PASS / 3 BLOCKED` (`AC-M02-53`, `AC-M10-87` `OP-01`; `AC-M08-64` `OP-02`).
  - `Stage-14-Dxx-Traceability.csv` (247): Desktop `243 PASS / 1 BLOCKED / 3 N/A`, Mobile `243 PASS / 1 BLOCKED / 3 N/A` (`M10-D36` `OP-01`; N/A P1/P2: `M02-D18`, `M03-D19`, `M06-D23`).
  - `Stage-14-P0-Traceability.csv` (86): Desktop `83 PASS / 3 BLOCKED`, Mobile `83 PASS / 3 BLOCKED` (`P0-M02-07`, `P0-M08-08`, `P0-M10-09`).
  - `Stage-14-E2E-Traceability.csv` (40): Desktop `39 PASS / 1 BLOCKED`, Mobile `39 PASS / 1 BLOCKED` (`E2E-34`, `POLICY_BLOCKED: OP-01/OP-02`).
- `python scripts/stage14_matrix.py` và `npm run test:requirements` (27/27 PASS, 1,426s) xác nhận toàn vẹn cấu trúc, không có PASS thiếu bằng chứng và không ngụy tạo PASS cho chính sách chưa duyệt.
- Ghi chú `ENVIRONMENT_BLOCKED` (`test:m02:rss*` trên Windows host RAM trống ~653–702 MiB, theo dõi tại Stage 15 `OS-VA3EQ0` / `REV-0008`) và ranh giới `OP-01` (ẩn thay vì xóa vật lý theo `0002`, chưa duyệt SLA retention/RPO/RTO) đã được đồng bộ vào các dòng CSV liên quan.

## 14.07 · Quality CI (`#812` → `#813` PASS 9/9) & đánh giá phát hành

- **Quality `#812`** (`97380571`, [Run #52711942977](https://github.com/MinhQuun/OurSpace/actions/runs/52711942977), 14m 1s): 7/9 PASS (`static-checks` 3m0s, `postgres-1` 8m8s, `postgres-2` 5m8s, `postgres-3` 9m37s, `e2e-content` 12m29s, `e2e-business` 13m52s, `e2e-security` 6m49s). `postgres-4` (6m10s) FAIL 1/73 duy nhất tại `test_unimplemented_jobs_cannot_report_completion` (`scripts/integration_cases/platform.py:167-173`, `AssertionError: '0' != '1'`) vì test cũ khẳng định đúng hành vi lỗi `REV-0114` trước migration `0001_restore_request_status.sql`.
- **Sửa test (`1437426986b48a6bc67f6d26b2ba0e48d31b1cf7`):** đổi đúng 2 dòng `j.status = 'pending'` và `j.completed_at IS NULL` trong `scripts/integration_cases/platform.py` (diff so với `991db11a` ngoài `Docs/`/`.knowns/` chỉ gồm duy nhất file này). Kiểm local PG17 tạm (`ourspace-s14-pgtest-2eeb24bb0c`) PASS 1/1 (4,670s); pre-commit gate (`check_quality`, `lint`, `typecheck`, `npm test` 426/426, `test:requirements` 27/27, `test:recovery:artifact` 5/5, `git diff --check`, secrets scan) PASS trong 1m39s.
- **Quality `#813`** (`1437426986b48a6bc67f6d26b2ba0e48d31b1cf7`, [Run #52714694049](https://github.com/MinhQuun/OurSpace/actions/runs/52714694049), attempt 1, `workflow_dispatch` trên `master`, **11m 37s**): **9/9 JOB PASS, 0 FAIL, 0 SKIP**:
  - `static-checks` 2m29s (Vitest 73/73 files, 426/426 tests)
  - `postgres-1` 8m21s (77/77), `postgres-2` 6m31s (57/57), `postgres-3` 6m11s (73/73), `postgres-4` 4m51s (73/73) — tổng **280/280** duy nhất (0 skip theo `quality_postgres.py:52`)
  - `e2e-content` 11m29s, `e2e-business` 10m17s, `e2e-security` 9m3s (Vitest 1/8 + 1/17), `verify` 2s.
- Đã đồng bộ SHA `1437426986b48a6bc67f6d26b2ba0e48d31b1cf7` vào 4 CSV (`python scripts/stage14_matrix.py` PASS) và chốt [Release Report](Stage-14-Release-Report.md): **Stage 14 = `IMPLEMENTED_BUT_POLICY_BLOCKED`**, **`RELEASE_READY = NO (IMPLEMENTED_BUT_POLICY_BLOCKED)`**. `OS-JJSD17` đã đóng `done` (6/6 task Stage 14 `done`; 5 task Stage 15 giữ nguyên `todo`).

## 14.08 · Quyết định PO V1.0, migration `0004`, Quality `#814` & Stage 14 `DONE`

- Ghi nhận chính thức 4 quyết định PO ngày 30/12/2026 (`OP-01`, `OP-02`, `OP-07`, `OP-03` & giữ `DEC-05/06`) tại [PO_V1_POLICY_DECISIONS_APPROVED.md](../PO_V1_POLICY_DECISIONS_APPROVED.md) (giữ nguyên `Docs/01` và archive).
- **Migration `db/migrations/0004_platform_enforce_hidden_trash_access.sql` (`dc6df75f99b5691fa64f918c13b48db5eecf5cc7`):** ẩn `hidden_at IS NOT NULL` khỏi `food_places.read_collections`, `app_internal.build_live_export_bundle` (`trashSummary`) và `app_internal.inspect_effective_resource_access` (`can_restore`); gia cố `app_internal.hide_trashed_item` (`denied` `42501`, `pg_advisory_xact_lock`, `FOR SHARE` trên `accounts`/`sessions`). Không cấp lại quyền 3 hàm purge cũ cho `ourspace_runtime`.
- **Regression tests mới:** `platform.py::test_op01_hidden_trash_inaccessible_across_m03_export_inspector_and_concurrent_hide` (PASS `9,242s`), `m10_account_lifecycle.py::test_op03_account_deletion_preserves_unsettled_debt_history_fail_closed` (PASS trong lô 10/11 → 11/11 sau sửa lookup `col_trash`), nâng cấp `E2E-34` (Capsule đồng sở hữu từ chối hủy đơn phương, pause `PausedDueToDisconnect`, không replay `request_id` cũ sau reconnect, thu hồi purge runtime).
- **Diễn tập phục hồi toàn hệ thống (`runId: d7d5db6e6fa5`):** **PASS** `26.334ms` (backup `1.066ms`, restore `3.155ms`, reconcile `110ms`, `203` bảng, **5 migration `0000..0004`**, dump `3.754.609 B`, envelope `5.036.957 B`, `6` objects / `521 B`, `7/7` failure drills, `10/10` invariants).
- **Build & E2E cô lập:** `$env:CIRCLE_NODE_TOTAL='5'; npm run build` PASS 182/182 routes (`23s`); `node scripts/run_stage14_e2e.mjs cross` **8/8 PASS** (`19,5s`, 0 SKIP; `E2E-34` desktop `777ms` / mobile `586ms`; SSR desktop `28–82ms`, mobile `30–88ms`).
- **Pre-commit gate (`task-700`, `1m43s`, 0 SKIP):** `git diff --check`, `check_quality`, `lint`, `typecheck`, unit `426/426`, `test:requirements` `27/27`, `test:recovery:artifact` `5/5`, secrets scan 4 file sạch.
- **Quality `#814`** (`dc6df75f99b5691fa64f918c13b48db5eecf5cc7`, [Run #52719892337](https://github.com/MinhQuun/OurSpace/actions/runs/52719892337), **11m 52s**, attempt 1): **9/9 JOB PASS, 0 FAIL, 0 SKIP** — `static-checks` 3m0s (Vitest 73/426), `postgres-1` 9m52s (77/77), `postgres-2` 6m6s (57/57), `postgres-3` 8m20s (73/73), `postgres-4` 5m9s (75/75) → **282/282** PG duy nhất, `e2e-content` 9m7s, `e2e-business` 10m39s, `e2e-security` 11m43s, `verify` 3s.
- **Ma trận 4 CSV (`dc6df75f`):** `python scripts/stage14_matrix.py` & `test:requirements` (27/27) PASS — **86/86 P0**, **763/763 AC**, **244 PASS + 3 N/A Dxx**, **40/40 E2E** cả desktop & mobile. `test:m02:rss*` vẫn `ENVIRONMENT_BLOCKED` (RAM trống `499 MiB` / `32.455 MiB`, theo dõi tại `OS-VA3EQ0`).
- **Kết luận:** **Stage 14 = `DONE`**, **`RELEASE_READY = NO (EXTERNAL_BLOCKED — 5 nghĩa vụ M02 Stage 15 & host RSS OS-VA3EQ0)`**.
