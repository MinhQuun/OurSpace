# Stage 14 · Đánh giá phát hành

**Stage 14: `DONE` · `RELEASE_READY: NO (EXTERNAL_BLOCKED — 5 nghĩa vụ M02 Stage 15 & host RSS OS-VA3EQ0)`** · 30/12/2026

[Chính sách PO V1.0](<../PO_V1_POLICY_DECISIONS_APPROVED.md>) · [Kiểm thử & diễn tập](Stage-14-Backup-Restore-Hardening.md) · [Audit P0 & OP](<../ReviewFindings/Stage-14-P0-Gap-Audit.md>) · [Hồ sơ review 30/12](<../ReviewFindings/History/2026-12-30.md>) · [Chỉ mục Build Report](<../03_OURSPACE_BUILD_REPORT.md>) · [Chỉ mục Findings](<../04_OURSPACE_REVIEW_FINDINGS.md>)

## 1. Kết luận tách bạch

| Hạng mục | Trạng thái | Căn cứ chính |
|---|---|---|
| **Stage 14** | **`DONE`** | Product Owner đã phê duyệt chính thức phạm vi V1.0 cho `OP-01`, `OP-02`, `OP-07`, `OP-03` ([PO_V1_POLICY_DECISIONS_APPROVED.md](<../PO_V1_POLICY_DECISIONS_APPROVED.md>)). Đã triển khai migration `0004_platform_enforce_hidden_trash_access.sql`, regression tests `OP-01`/`OP-03`, nâng cấp `E2E-34`, diễn tập backup/restore `0000..0004` (`d7d5db6e6fa5`), đạt **86/86 P0**, **763/763 AC**, **244 PASS + 3 N/A Dxx**, **40/40 E2E** cả desktop & mobile, **Quality `#814` 9/9 PASS (282/282 PG, 0 SKIP)** trên `dc6df75f`, và 2 review độc lập cuối **`ACCEPT`**. |
| **`RELEASE_READY`** | **`NO (EXTERNAL_BLOCKED)`** | Đánh giá trung thực tách biệt với Stage 14 `DONE`: (1) 5 nghĩa vụ vận hành production M02 bàn giao Stage 15 đang **`EXTERNAL_BLOCKED`** (`REV-0004/0007/0008/0015` giữ `FIXED_PENDING_REVIEW`); (2) `test:m02:rss` & `test:m02:rss:synthetic` bị **`ENVIRONMENT_BLOCKED`** trên Windows host hiện tại (RAM trống **499 MiB** < ngưỡng 1,4 / 1,8 GB; theo dõi tại `OS-VA3EQ0`). |
| **Triển khai & Export production** | **CHƯA DEPLOY / CHƯA BẬT** | Không triển khai Stage 15, không deploy staging/production, không bật billing, cloud, secrets hay `.github/workflows/media-export-cleanup.yml`. |

> Không có lỗi sản phẩm `CRITICAL` / `HIGH` / `MEDIUM` nào còn `OPEN` (`116` finding: `112 VERIFIED_FIXED`, `4 FIXED_PENDING_REVIEW` của Stage 04 vận hành đích, `0 OPEN`).

## 2. Mốc mã nguồn & Quality CI

- **App / SQL / Test source cuối (`FINAL_DONE_SHA`):** `dc6df75f99b5691fa64f918c13b48db5eecf5cc7` (`14.08` — `0004_platform_enforce_hidden_trash_access.sql`, `OP-01`/`OP-03` PG tests, nâng cấp `E2E-34`).
- **Mốc trước đó:** `991db11a` (`14.05`, `REV-0116`), `14374269` (`14.07`, `platform.py` `REV-0114`, Quality `#813` 9/9 PASS 280 PG trong 11m37s), `04f9e42d` (docs checkpoint `14.07`).
- **Quality `#814`** (`dc6df75f99b5691fa64f918c13b48db5eecf5cc7`, [Run #52719892337](https://github.com/MinhQuun/OurSpace/actions/runs/52719892337), attempt 1, `workflow_dispatch` trên `master`, **tổng 11m 52s**): **9/9 JOB PASS, 0 FAIL, 0 SKIP**:

| Job | Kết quả | Thời lượng | Ghi chú kiểm chứng |
|---|---|---|---|
| `static-checks` | PASS | 3m 0s | Vitest: **73/73 file, 426/426 PASS** |
| `postgres-1` | PASS | 9m 52s | `photobooks_`, `media_`: **77/77** (0 skip theo `quality_postgres.py:52`) |
| `postgres-2` | PASS | 6m 6s | `places_`, `travel_planner_`, `calendar_`: **57/57** (0 skip) |
| `postgres-3` | PASS | 8m 20s | `bucket_list`, `budget_savings`, `account_platform`: **73/73** (0 skip) |
| `postgres-4` | PASS | 5m 9s | `platform`, `m08_`, `m09_`, `m10_`: **75/75** (0 skip; gồm test `OP-01` & `OP-03` mới) |
| `e2e-content` | PASS | 9m 7s | M01 / M03 / M04 Playwright |
| `e2e-business` | PASS | 10m 39s | M05–M09 Playwright |
| `e2e-security` | PASS | 11m 43s | Vitest 1/8 + 1/17, auth/database/auth-http |
| `verify` | PASS | 3s | Toàn bộ 8 job song song xanh |

Inventory 4 shard PG: `77 + 57 + 73 + 75 = 282` ID duy nhất (`quality_postgres.partition(discover())`). `e2e/cross-module/` (gồm `E2E-31` & `E2E-34` mới) và `e2e/media-library/` (63 ca) cùng diễn tập phục hồi toàn hệ thống được kiểm cô lập ngoài CI (mục 4–5).

## 3. Ma trận nghiệm thu M01–M10 (`desktop` & `mobile`)

Nguồn làm việc (SHA `dc6df75f99b5691fa64f918c13b48db5eecf5cc7`, ngoại trừ 3 dòng Dxx `NOT_APPLICABLE_WITH_REASON` để rỗng SHA): [763 AC](Stage-14-AC-Traceability.csv) · [247 Dxx](Stage-14-Dxx-Traceability.csv) · [86 P0](Stage-14-P0-Traceability.csv) · [40 E2E](Stage-14-E2E-Traceability.csv). `python scripts/stage14_matrix.py` và `npm run test:requirements` (27/27) PASS.

| Module | P0 (PASS/Tổng) | AC (PASS/Tổng) | Dxx (PASS/N/A/Tổng) | Ghi chú |
|---|---|---|---|---|
| M01 | 10 / 10 | 72 / 72 | 15 / 0 / 15 | Đạt cả desktop & mobile |
| M02 | 8 / 8 | 66 / 66 | 19 / 1 / 20 | `P0-M02-07`, `AC-M02-53` đạt theo PO V1.0 `OP-01` (ẩn, không xóa vật lý); `M02-D18` N/A (P2); `test:m02:rss*` `ENVIRONMENT_BLOCKED` (`OS-VA3EQ0`) |
| M03 | 8 / 8 | 80 / 80 | 19 / 1 / 20 | `REV-0112`/`REV-0113` `VERIFIED_FIXED`; `0004` lọc ẩn khỏi `collections`; `M03-D19` N/A (P2) |
| M04 | 8 / 8 | 70 / 70 | 22 / 0 / 22 | Đạt cả desktop & mobile |
| M05 | 8 / 8 | 75 / 75 | 22 / 0 / 22 | Đạt cả desktop & mobile |
| M06 | 8 / 8 | 75 / 75 | 23 / 1 / 24 | `M06-D23` N/A (P1) |
| M07 | 10 / 10 | 85 / 85 | 30 / 0 / 30 | `REV-0115` `VERIFIED_FIXED` (`0003`); `OP-03` nợ sau xóa tài khoản fail-closed |
| M08 | 8 / 8 | 85 / 85 | 30 / 0 / 30 | `P0-M08-08`, `AC-M08-64` đạt theo PO V1.0 `OP-02` (không hủy đơn phương) |
| M09 | 8 / 8 | 65 / 65 | 24 / 0 / 24 | `OP-07` in-app `DEC-07` theo PO V1.0 |
| M10 | 10 / 10 | 90 / 90 | 40 / 0 / 40 | `P0-M10-09`, `AC-M10-87`, `M10-D36` đạt theo PO V1.0 `OP-01`/`OP-03`; `REV-0114` (`0001`), `0004` |
| **Tổng** | **86 / 86** | **763 / 763** | **244 / 3 / 247** | **E2E-01..40: 40 / 40 PASS** (desktop & mobile; không thực hiện physical purge) |

## 4. Backup tự động & diễn tập phục hồi toàn hệ thống (`runId: d7d5db6e6fa5`)

Chạy trên Docker network + PostgreSQL 17 + Storage tạm riêng biệt (`scripts/stage14_system_recovery_drill.mjs`, nhãn `ourspace.stage14.run`, cổng loopback động, không chạm `ourspace-local-*`). Full physical purge, backup rotation SLA và RPO/RTO production nằm ngoài phạm vi V1.0 theo PO 30/12/2026.

- **Thời lượng thực đo:** Tổng **26.334ms** — backup **1.066ms**, restore **3.155ms**, reconcile **110ms**.
- **Kích thước & đối tượng:** 203 bảng, **5 migration (`0000..0004`)**, dump **3.754.609 B**, envelope **5.036.957 B**, **6 object Storage / 521 B** thuộc đủ 3 lớp (`binary_objects` 4, `media_export_artifacts` 1, `trip_documents` 1). Ghi đồng thời bị loại khỏi snapshot `pg_export_snapshot`.
- **7/7 failure drills PASS · 10/10 bất biến PASS:** không hồi sinh ACL, Published/Seal/Paused bất biến, worker idempotent, `E2E-35` FX `JPY = 0 settled` & `VND = ±50.500`, `E2E-38/39/40`, Trash ≥720h & mục ẩn `OP-01` (`0002`/`0004`), M02 export TTL 24h & lease reclaim, `restore_jobs` giữ `approved`.
- **`test:recovery:artifact`:** 5/5 PASS (`142,7ms`).

## 5. Hardening, bảo mật, hiệu năng & A11y

- **`npm audit --omit=dev --audit-level=high`:** PASS (exit 0; 1 `moderate` `semver` `GHSA-rfgr-cjwv-66j6`, 0 `high`/`critical`).
- **Quét secrets toàn lịch sử Git (`git cat-file --batch`):** 8.942 blobs, **0 findings** (3 tệp nhị phân archive cũ).
- **`e2e/cross-module/` (`scripts/run_stage14_e2e.mjs`, `ourspace_runtime`):** **8/8 PASS** (`19,5s`, 0 SKIP) trên `Desktop Chrome` và `Pixel 7`:
  - Hardening (12 API 401/403/405, XSS text thuần, SQLi parameterized, thu hồi phiên 401/403, `/api/health`).
  - A11y & hiệu năng 13 route (`prefers-reduced-motion: reduce`, 0 button không nhãn, 0 tràn ngang kể cả zoom font 125%, Tab focus hợp lệ; SSR Desktop **28–82ms**, Mobile Pixel 7 **30–88ms**).
  - `E2E-31`: 10/10 module write/read/deny parity + C thấy 0 trên M01–M09.
  - **`E2E-34` (nâng cấp PO V1.0 `OP-01`/`OP-02`):** desktop `777ms`, mobile `586ms` — Capsule đồng sở hữu từ chối hủy đơn phương (`pendingConsent`, `decideANull === null`, `decideASelf === null`), tạm dừng `PausedDueToDisconnect` khi Disconnect, replay `request_id` cũ sau reconnect trả `null`, `unlock_at`/`original_unlock_at`/snapshot `sha256` bất biến, B không thấy plaintext, và 3 hàm purge vật lý bị thu hồi khỏi `ourspace_runtime`.
- **`e2e/media-library/` (63 ca):** **63/63 PASS** (lượt đầy đủ 62/63 phát hiện `REV-0116`, sau vá `image-editor.tsx` & rebuild 182/182 routes đạt 2/2).
- **`test:m02:rss` & `test:m02:rss:synthetic`:** **`ENVIRONMENT_BLOCKED`** trên Windows host (RAM trống đo lúc `14.08` là **499 MiB** / 32.455 MiB < guard 1,4 / 1,8 GB). Không nới guard; theo dõi đo RSS host đích ở Stage 15 `OS-VA3EQ0` (`REV-0008`).

## 6. Tổng hợp review độc lập

| Phiên review | Phạm vi | Kết luận | Xử lý |
|---|---|---|---|
| `review_m03` | `REV-0112`, `REV-0113` (`OS-JNGNWX`) | `ACCEPT` | `VERIFIED_FIXED` |
| `review_recovery` | `0001` (`REV-0114`, `OS-QE4Q1Q`) | `ACCEPT` | `VERIFIED_FIXED`, `platform.py` đồng bộ ở `14.07` |
| `review_policy` | `0002` (`OS-8PR5DA`, `OP-01`) | `ACCEPT` | Gia cố tiếp tại `0004` (`14.08`) |
| `review_recovery_s14` | `0003` (`REV-0115`) & drill | `ACCEPT` | `VERIFIED_FIXED` |
| `stage14_security_domain_reviewer` | `5fdb2f41..97380571` & `REV-0116` | `ACCEPT` | 0 CRITICAL/HIGH/MEDIUM; 2/4 lưu ý LOW đã khắc phục trong `0004` (`advisory lock`, `FOR SHARE`, `42501 denied`) |
| `stage14_release_ledger_reviewer` | 4 CSV, `Docs/03`, `Docs/04`, 5 task Stage 15 | `CHANGES_REQUIRED` (chỉ docs) | Đã đồng bộ hoàn toàn |
| `stage14_final_tech_reviewer` | `0004`, test `OP-01`/`OP-03`, `E2E-34`, recovery `0000..0004` | **`ACCEPT`** | 0 CRITICAL/HIGH/MEDIUM; 2/4 lưu ý LOW cũ đã đóng; ghi nhận LOW defense-in-depth (`hidden_at IS NULL` bổ sung sau) |
| `stage14_final_release_reviewer` | `PO_V1_POLICY_DECISIONS_APPROVED.md`, 4 CSV (86/763/247/40), toàn bộ docs | **`CHANGES_REQUIRED` → đã khắc phục** | Đã sửa `{p}` ở 8 dòng CSV, đồng bộ RAM `499 MiB`, dòng `OP-01/02` ở `Docs/03`, `0001..0004` & LOW #1 ở Audit, đóng `OS-RBWTYD`; đồng ý Stage 14 `DONE` & `RELEASE_READY: NO` |

## 7. Năm nghĩa vụ M02 bàn giao Stage 15 (giữ nguyên, không triển khai)

Giữ [quyết định nghiệm thu `04.148` và checklist M02](<../M02_EXPORT_CLEANUP_DEPLOYMENT.md>). Không mở lại Stage 04, không bật export production/cleanup/cloud/secrets/billing.

| Finding MEDIUM | Trách nhiệm Stage 15 | Task Knowns (`todo`) |
|---|---|---|
| `REV-0004` (`FIXED_PENDING_REVIEW`) | Provision hai bucket private (`media`, `media-exports`) và probe upload/hash/deny/delete tại đích | `OS-4G1B04` |
| `REV-0007` (`FIXED_PENDING_REVIEW`) | Worker do host quản lý, giám sát restart, health và xoay token | `OS-X1B120` |
| `REV-0008` (`FIXED_PENDING_REVIEW`) | Đo RSS trên host đích (`test:m02:rss*`), giới hạn RAM và concurrency một replica | `OS-VA3EQ0` |
| `REV-0015` (`FIXED_PENDING_REVIEW`) | Bằng chứng lịch cleanup thật (`media-export-cleanup.yml`), quyền và dọn đúng đối tượng | `OS-0JGV3C` |
| `REV-0007`, `REV-0015` | Quan sát, cảnh báo lỗi và chứng minh retry vận hành | `OS-WHNT83` |
