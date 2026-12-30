# Stage 14 · Đối chiếu P0

**`DONE`** · [Chính sách PO V1.0](<../PO_V1_POLICY_DECISIONS_APPROVED.md>) · [Release](../BuildReports/Stage-14-Release-Report.md) · [Hồ sơ ngày 30/12](History/2026-12-30.md)

| Module | P0 | AC | Dxx | Hồ sơ sở hữu |
|---|---:|---:|---:|---|
| M01 | 10 | 72 | 15 | [Stage 5](Stage-05-P0-Gap-Audit.md) |
| M02 | 8 | 66 | 20 | [Stage 4](Stage-04-P0-Gap-Audit.md) |
| M03 | 8 | 80 | 20 | [Stage 7](Stage-07-P0-Gap-Audit.md) |
| M04 | 8 | 70 | 22 | [Stage 8](Stage-08-P0-Gap-Audit.md) |
| M05 | 8 | 75 | 22 | [Stage 6](Stage-06-P0-Gap-Audit.md) |
| M06 | 8 | 75 | 24 | [Stage 9](Stage-09-P0-Gap-Audit.md) |
| M07 | 10 | 85 | 30 | [Stage 10](Stage-10-P0-Gap-Audit.md) |
| M08 | 8 | 85 | 30 | [Stage 11](Stage-11-P0-Gap-Audit.md) |
| M09 | 8 | 65 | 24 | [Stage 12](Stage-12-P0-Gap-Audit.md) |
| M10 | 10 | 90 | 40 | [Stage 13](Stage-13-P0-Gap-Audit.md) |

`python scripts/stage14_matrix.py` đối chiếu ID, nội dung và dòng trong BRD, ánh xạ nhóm chính và trạng thái theo nền tảng. AC kiểm hành vi V1.0, kể cả từ chối chức năng ngoài phạm vi. Phần P1/P2 chỉ ghi nhận ở Dxx. M08 không có AC riêng cho Disconnect. P0-M08-07 đối chiếu M10 D35, AC-M10-84 và DEC-02, E2E-25/29. Cần so từng assertion trước khi tính PASS. Kiểm tự động chỉ xác nhận cấu trúc và trường bằng chứng.

## REV-0114

HIGH · VERIFIED_FIXED · [Kết quả](../BuildReports/Stage-14-Backup-Restore-Hardening.md#1402)

review_recovery trên 5fdb2f41 phát hiện create_restore_job gắn completed và completed_at ngay sau xác minh hash. BackupPanel báo thành công dù chưa thực thi. OS-QE4Q1Q, P0-M10-08, D31, AC-M10-70..73/78. Kiểm tra cả D31 shared và full_system. Không sửa baseline đã khóa.

## Recovery và chính sách

- OS-3M0F2H, E2E-30. M10 thay đổi quyền và nghiệp vụ trước khi chụp. Thiếu đối soát sau khi chụp, bucket đích độc lập, tài liệu Trip, artifact export và replay editor đã lưu. Chỉ manifest chưa chứng minh backup.
- review_policy yêu cầu ghép partial FX và pg_restore cho E2E-35, AC-M07-23/26/65/82. Đối soát cả hai tài khoản và retry cùng command.
- Tiếp nối [CT-01..08, CR-001..024 và DEC-01..07](Stage-13-P0-Gap-Audit.md). [OP-03/04](../BuildReports/Stage-10-Budget-Savings.md) giới hạn đối soát nợ cũ đã xác nhận trong cửa sổ 30 ngày, không tự gán phần dư hoặc FX. OP-05/06 giữ DEC-05/06, chưa có duyệt mở rộng UX. Kiểm AC-M05-31..40/71 và E2E-10..14/36/37.
- *(Mốc lịch sử `14.01` — đã được chốt ngày 30/12/2026 tại [PO_V1_POLICY_DECISIONS_APPROVED.md](../PO_V1_POLICY_DECISIONS_APPROVED.md)):* OP-01 ẩn mục hết hạn ≥720h khỏi Thùng rác, giữ DB/Storage, không mặc định purge bản sao/file/backup; OP-02 không cho phép hủy đơn phương Capsule đồng sở hữu đang `sealed`.
- *(Mốc lịch sử `14.01` — đã được chốt ngày 30/12/2026 tại [PO_V1_POLICY_DECISIONS_APPROVED.md](../PO_V1_POLICY_DECISIONS_APPROVED.md)):* OP-07 dùng thông báo in-app `DEC-07` (`AC-M09-33/36/38/39`, `AC-M10-60/62/65`, `E2E-26/27/32/40`); gộp/expiry/lock-screen/push/email ngoài P0 V1.0.

## OS-8PR5DA · 14.03

[OP-01](../BuildReports/Stage-14-Backup-Restore-Hardening.md#1403) áp dụng ẩn tại giao diện và vai trò runtime, giữ dữ liệu. review_policy ACCEPT sau khi giới hạn batch theo danh sách xác nhận. Đã kiểm mốc 720 giờ, từ chối sai chủ, sai manifest, mục ngoài danh sách, không tạo audit trùng và không cho khôi phục mục đã ẩn. Các hàm bảo trì cũ còn trong baseline, không cấp cho runtime. Không dùng chúng để nghiệm thu xóa vật lý. E2E-34 vẫn cần đối chiếu điều kiện hủy Capsule và yêu cầu full purge.

## REV-0115

HIGH · VERIFIED_FIXED · [Kết quả](../BuildReports/Stage-14-Backup-Restore-Hardening.md#1404-diễn-tập-backuprestore-toàn-hệ-thống--vá-rev-0115)

Diễn tập phục hồi toàn hệ thống (`14.04`) phát hiện `budget_savings.settlement_visible` truyền `NULL` vào `budget_savings.reconciliation_open()` khi `s.expense_id IS NULL` (mọi khoản tất toán FX `settlement.create_cross_currency`). Khi Space chuyển `disconnecting`/`frozen` trong cửa sổ 30 ngày (`DEC-03`), `d.initiated_at > NULL` trả `FALSE`, làm ẩn khoản tất toán FX đã xác nhận trước Disconnect, hồi sinh nợ đã trả và chặn replay idempotent (`42501 forbidden`). Migration `db/migrations/0003_preserve_pre_disconnect_settlements.sql` truyền `COALESCE(s.decided_at, s.created_at)` để giữ các khoản trước Disconnect và vẫn fail-closed cho sau Disconnect, quá 30 ngày, `closed`, non-member C và tài khoản đã xóa (OP-03). `review_recovery_s14` **`ACCEPT`**. Regression `test_rev0115_pre_disconnect_fx_settlement_preserved` và diễn tập `ce7c4b13b01f` PASS.

## REV-0116

MEDIUM · VERIFIED_FIXED · [Kết quả](../BuildReports/Stage-14-Backup-Restore-Hardening.md#1405-hardening-hiệu-năng-a11y-m02-e2e--cross-module-rev-0116)

Chạy đầy đủ 18 spec M02 Playwright (`14.05`) phát hiện race condition trong `src/modules/media-library/features/media/viewer/image-editor.tsx`: hàm `loadVariant` thiếu `AbortController` và sequence counter nên khi người dùng bấm `"Xem bản gốc"` (hoặc chuyển sang variant khác/unmount) trong lúc fetch variant cũ chưa hoàn tất, phản hồi cũ ghi đè lại ảnh hiển thị (hoặc gọi `denied()` sai). Tái hiện 2/2 FAIL (desktop + Pixel 7) ở `task-360`. Đã vá bằng `variantRequestId` + `variantAbort`, rebuild và xác minh `image-editor.spec.ts` đạt 2/2 PASS (`task-376`: desktop 4,9s, mobile 3,0s).

## Tổng hợp ma trận 14.08 (PO V1.0 30/12/2026, SHA `dc6df75f99b5691fa64f918c13b48db5eecf5cc7`, Quality `#814` 9/9 PASS)

Kiểm tra tự động bằng `python scripts/stage14_matrix.py` và `npm run test:requirements` (27/27 PASS, 1,118s):

| Bảng | Tổng | Desktop | Mobile | Ghi chú ngoại lệ |
|---|---:|---|---|---|
| [AC](../BuildReports/Stage-14-AC-Traceability.csv) | 763 | **763 PASS** | **763 PASS** | `AC-M02-53`, `AC-M10-87` đạt theo PO V1.0 `OP-01`; `AC-M08-64` theo `OP-02`; `AC-M09-33/36/38/39`, `AC-M10-60/62/65` theo `OP-07` |
| [Dxx](../BuildReports/Stage-14-Dxx-Traceability.csv) | 247 | **244 PASS · 3 N/A** | **244 PASS · 3 N/A** | `M10-D36` đạt theo PO V1.0 `OP-01/03`; N/A P1/P2: `M02-D18`, `M03-D19`, `M06-D23` |
| [P0](../BuildReports/Stage-14-P0-Traceability.csv) | 86 | **86 PASS** | **86 PASS** | `P0-M02-07`, `P0-M10-09` (`OP-01`), `P0-M08-08` (`OP-02`) đạt theo PO V1.0 |
| [E2E](../BuildReports/Stage-14-E2E-Traceability.csv) | 40 | **40 PASS** | **40 PASS** | `E2E-34` đạt theo PO V1.0 `OP-01/02` (không thực hiện physical purge) |

## Đối chiếu CT-01..08, CR-001..024, DEC-01..07 và OP-01..07

- **CT-01..08:** Đã kiểm chứng liên module qua `m10_contracts_ct01_ct08.py` (2/2 PASS), `budget_savings.py` (`REV-0115`), `stage14_system_recovery_drill.mjs` (`ce7c4b13b01f`) và `e2e/cross-module/journeys-p0.spec.ts` (`E2E-31`).
- **CR-001..024:** Kế thừa đối chiếu từ [Stage 13](Stage-13-P0-Gap-Audit.md), không phát hiện xung đột mới sau các migration `0001..0004`.
- **DEC-01..07:** Giữ nguyên A1–A5 đã phê duyệt; không tự mở rộng chính sách chưa duyệt.

| OP | Trạng thái Stage 14 | Phần đã kiểm chứng | Phạm vi ngoài V1.0 / không hỗ trợ (theo PO 30/12) |
|---|---|---|---|
| OP-01 | **Đã duyệt PO V1.0 (30/12)** | Ẩn mục hết hạn ≥720h khỏi Thùng rác/M03/export `trashSummary`/Privacy Inspector `can_restore` (`0002`, `0004`); giữ DB/Storage; thu hồi purge runtime; bảo toàn dữ liệu Partner khi xóa tài khoản | Full physical purge, SLA xóa vật lý, xoay vòng backup & RPO/RTO production nằm ngoài phạm vi V1.0 |
| OP-02 | **Đã duyệt PO V1.0 (30/12)** | Không hủy đơn phương Capsule đồng sở hữu đang `sealed`; yêu cầu đồng thuận 2 bên; pause `PausedDueToDisconnect`; không replay `request_id` cũ; giữ bất biến Seal/`unlock_at` (`E2E-34`) | Hủy đơn phương và phân xử tranh chấp không hỗ trợ trong V1.0 |
| OP-03 | **Đã duyệt PO V1.0 (30/12)** | Giữ phạm vi Stage 10; nợ chưa tất toán sau xóa tài khoản được bảo toàn lịch sử & xử lý fail-closed (`test_op03_account_deletion_preserves_unsettled_debt_history_fail_closed`) | Không tự xác nhận thanh toán, xóa nợ, chuyển nghĩa vụ hay đổi số dư |
| OP-04 | Đã chốt phạm vi Stage 10 | Minor units chính xác (`101001 VND` = `50501` + `50500`), phần dư tường minh, FX thủ công đồng thuận hai bên (`acceptFx: true`), replay sau restore | Không tự thay đổi công thức nếu không có yêu cầu mới |
| OP-05 | Giữ `DEC-05` | Canonical Event ID, split `this-and-following`, unlink không cascade | Giữ nguyên `DEC-05` |
| OP-06 | Giữ `DEC-06` | `29/02`, ngày `31`, DST, MM/DD không bịa năm | Giữ nguyên `DEC-06` |
| OP-07 | **Đã duyệt PO V1.0 (30/12)** | In-app `DEC-07`: kiểm quyền nguồn khi mở, dedup, Quiet Hours, stale CTA (`AC-M09-33/36/38/39`, `AC-M10-60/62/65`) | Gộp thông báo, expiry tùy chỉnh, lock-screen preview, push/email ngoài P0 V1.0 |

## Ngoại lệ môi trường & lưu ý LOW (review độc lập cuối)

- **`ENVIRONMENT_BLOCKED` (`test:m02:rss`, `test:m02:rss:synthetic`):** Bị guard RAM trống trên Windows host (**499 MiB** / 32.455 MiB tại `14.08`, ~653–702 MiB tại `14.05`, < ngưỡng 1,4 / 1,8 GB). Không nới guard. Đo RSS trên host đích thuộc `REV-0008` / Stage 15 `OS-VA3EQ0` (đã có số đo lịch sử ở `04.145`). Đã ghi chú trong `AC-M02-54`, `M02-D14`, `P0-M02-08`.
- **Bốn lưu ý LOW từ `stage14_security_domain_reviewer` (`ACCEPT`, 0 CRITICAL/HIGH/MEDIUM):**
  1. `db/migrations/0002_hide_expired_trash.sql` (`hide_trashed_item`): *(đã khắc phục ở `0004_platform_enforce_hidden_trash_access.sql` — thêm `pg_advisory_xact_lock` theo `(actor, p_command)`, `denied` `42501` khi `actor IS NULL`, và lock `FOR SHARE` trên `accounts`/`sessions`).*
  2. `scripts/stage14_system_recovery_drill.mjs`: bước restore chưa lặp `verifyBindings()` cho toàn bảng `travel_planner.trip_documents` (mới kiểm SHA-256 fixture `tripDocObj`); mục orphan cleanup mới diễn tập trong grace period (`0`), chưa diễn tập sau khi hết grace period.
  3. `e2e/cross-module/hardening-a11y.spec.ts`: test cookie flags mới nạp cookie qua `context.addCookies(...)` thay vì assert `Set-Cookie` từ auth response; kiểm SQLi mới assert `status < 500`; `checks.lang` chưa assert; kiểm `Tab` chỉ assert `focusedTag.length > 0`.
  4. `Docs/04_OURSPACE_REVIEW_FINDINGS.md`: thiếu 2 dòng `REV-0115`/`REV-0116` (đã khắc phục trong `14.07`).
