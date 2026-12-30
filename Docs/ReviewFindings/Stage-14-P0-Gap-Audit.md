# Stage 14 · Đối chiếu P0

**IN_PROGRESS** · [Release](../BuildReports/Stage-14-Release-Report.md) · [Hồ sơ ngày 30/12](History/2026-12-30.md)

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
- OP-01, quyết định PO ngày 30/12 trong phiên Stage 14. Xóa thường đưa vào Thùng rác, xóa vĩnh viễn tạm ẩn khỏi Thùng rác và giữ dữ liệu trong DB. Không mặc định purge bản sao, file hoặc backup. OS-8PR5DA. Xem AC-M02-53, M08-64/83, M09-19/20/54/57, M10-70/87. E2E-34 chặn phần full purge, kiểm riêng consent và Seal. OP-02 chưa có căn cứ hủy đơn phương khi một bên không phản hồi.
- OP-07, kiểm quyền, chống lặp và dữ liệu stale theo DEC-07 với AC-M09-33/36/38/39, M10-60/62/65 và E2E-26/27/32/40. Chưa có quyết định về ngưỡng gộp, hết hiệu lực, màn hình khóa hay kênh khác.

## OS-8PR5DA · 14.03

[OP-01](../BuildReports/Stage-14-Backup-Restore-Hardening.md#1403) áp dụng ẩn tại giao diện và vai trò runtime, giữ dữ liệu. review_policy ACCEPT sau khi giới hạn batch theo danh sách xác nhận. Đã kiểm mốc 720 giờ, từ chối sai chủ, sai manifest, mục ngoài danh sách, không tạo audit trùng và không cho khôi phục mục đã ẩn. Các hàm bảo trì cũ còn trong baseline, không cấp cho runtime. Không dùng chúng để nghiệm thu xóa vật lý. E2E-34 vẫn cần đối chiếu điều kiện hủy Capsule và yêu cầu full purge.

## REV-0115

HIGH · VERIFIED_FIXED · [Kết quả](../BuildReports/Stage-14-Backup-Restore-Hardening.md#1404-diễn-tập-backuprestore-toàn-hệ-thống--vá-rev-0115)

Diễn tập phục hồi toàn hệ thống (`14.04`) phát hiện `budget_savings.settlement_visible` truyền `NULL` vào `budget_savings.reconciliation_open()` khi `s.expense_id IS NULL` (mọi khoản tất toán FX `settlement.create_cross_currency`). Khi Space chuyển `disconnecting`/`frozen` trong cửa sổ 30 ngày (`DEC-03`), `d.initiated_at > NULL` trả `FALSE`, làm ẩn khoản tất toán FX đã xác nhận trước Disconnect, hồi sinh nợ đã trả và chặn replay idempotent (`42501 forbidden`). Migration `db/migrations/0003_preserve_pre_disconnect_settlements.sql` truyền `COALESCE(s.decided_at, s.created_at)` để giữ các khoản trước Disconnect và vẫn fail-closed cho sau Disconnect, quá 30 ngày, `closed`, non-member C và tài khoản đã xóa (OP-03). `review_recovery_s14` **`ACCEPT`**. Regression `test_rev0115_pre_disconnect_fx_settlement_preserved` và diễn tập `ce7c4b13b01f` PASS.

## REV-0116

MEDIUM · VERIFIED_FIXED · [Kết quả](../BuildReports/Stage-14-Backup-Restore-Hardening.md#1405-hardening-hiệu-năng-a11y-m02-e2e--cross-module-rev-0116)

Chạy đầy đủ 18 spec M02 Playwright (`14.05`) phát hiện race condition trong `src/modules/media-library/features/media/viewer/image-editor.tsx`: hàm `loadVariant` thiếu `AbortController` và sequence counter nên khi người dùng bấm `"Xem bản gốc"` (hoặc chuyển sang variant khác/unmount) trong lúc fetch variant cũ chưa hoàn tất, phản hồi cũ ghi đè lại ảnh hiển thị (hoặc gọi `denied()` sai). Tái hiện 2/2 FAIL (desktop + Pixel 7) ở `task-360`. Đã vá bằng `variantRequestId` + `variantAbort`, rebuild và xác minh `image-editor.spec.ts` đạt 2/2 PASS (`task-376`: desktop 4,9s, mobile 3,0s).

## Tổng hợp ma trận 14.06 (source `991db11a4b29f87b7d44a55a7eae4451e8b6c24e`)

Kiểm tra tự động bằng `python scripts/stage14_matrix.py` và `npm run test:requirements` (27/27 PASS, 1,426s):

| Bảng | Tổng | Desktop | Mobile | Ghi chú ngoại lệ |
|---|---:|---|---|---|
| [AC](../BuildReports/Stage-14-AC-Traceability.csv) | 763 | 760 PASS · 3 BLOCKED | 760 PASS · 3 BLOCKED | `AC-M02-53`, `AC-M10-87` (`OP-01`), `AC-M08-64` (`OP-02`) |
| [Dxx](../BuildReports/Stage-14-Dxx-Traceability.csv) | 247 | 243 PASS · 1 BLOCKED · 3 N/A | 243 PASS · 1 BLOCKED · 3 N/A | `M10-D36` (`OP-01`); P1/P2: `M02-D18`, `M03-D19`, `M06-D23` |
| [P0](../BuildReports/Stage-14-P0-Traceability.csv) | 86 | 83 PASS · 3 BLOCKED | 83 PASS · 3 BLOCKED | `P0-M02-07` (`OP-01`), `P0-M08-08` (`OP-02`), `P0-M10-09` (`OP-01`) |
| [E2E](../BuildReports/Stage-14-E2E-Traceability.csv) | 40 | 39 PASS · 1 BLOCKED | 39 PASS · 1 BLOCKED | `E2E-34` (`OP-01/OP-02`, phần kỹ thuật Seal/consent/hide đã kiểm) |

## Đối chiếu CT-01..08, CR-001..024, DEC-01..07 và OP-01..07

- **CT-01..08:** Đã kiểm chứng liên module qua `m10_contracts_ct01_ct08.py` (2/2 PASS), `budget_savings.py` (`REV-0115`), `stage14_system_recovery_drill.mjs` (`ce7c4b13b01f`) và `e2e/cross-module/journeys-p0.spec.ts` (`E2E-31`).
- **CR-001..024:** Kế thừa đối chiếu từ [Stage 13](Stage-13-P0-Gap-Audit.md), không phát hiện xung đột mới sau các migration `0001..0003`.
- **DEC-01..07:** Giữ nguyên A1–A5 đã phê duyệt; không tự mở rộng chính sách chưa duyệt.

| OP | Trạng thái Stage 14 | Phần đã kiểm chứng | Phần còn `POLICY_BLOCKED` (chờ PO) |
|---|---|---|---|
| OP-01 | `POLICY_BLOCKED` (một phần đã chốt 30/12) | Ẩn mục hết hạn ≥720h khỏi Thùng rác, giữ DB, thu hồi quyền purge runtime (`0002`, `OS-8PR5DA`); bảo toàn dữ liệu đối tác khi xóa tài khoản | Xóa vật lý toàn phần (full physical purge), thời hạn lưu trữ/xoay vòng backup và SLA xử lý xóa tài khoản (`AC-M02-53`, `AC-M10-87`, `M10-D36`, `E2E-34`) |
| OP-02 | `POLICY_BLOCKED` | Seal bất biến, `original_unlock_at` không đổi, không reveal sớm, pause khi Disconnect D35 | Hủy đơn phương Capsule đồng sở hữu và thẩm quyền đặt/bỏ hold khi tranh chấp/offline (`AC-M08-64`, `P0-M08-08`, `E2E-34`) |
| OP-03 | Đã chốt phạm vi Stage 10 (còn biên hậu Delete) | Cửa sổ 30 ngày giữ khoản đã xác nhận trước Disconnect (gồm FX `REV-0115`); quá 30 ngày/closed/tài khoản xóa fail-closed | Quy trình ngoại lệ cho khoản nợ chưa tất toán sau khi một bên đã xóa tài khoản vĩnh viễn |
| OP-04 | Đã chốt phạm vi Stage 10 | Minor units chính xác (`101001 VND` = `50501` + `50500`), phần dư tường minh, FX thủ công đồng thuận hai bên (`acceptFx: true`), replay sau restore | Không tự thay đổi công thức nếu PO bổ sung yêu cầu độ chính xác tỷ giá/rounding mới |
| OP-05 | Giữ `DEC-05` | Canonical Event ID, split `this-and-following`, unlink không cascade | Mở rộng UX nhánh xung đột/branching ngoài `DEC-05` |
| OP-06 | Giữ `DEC-06` | `29/02`, ngày `31`, DST, MM/DD không bịa năm | Mở rộng UX hiển thị DST fold ngoài `DEC-06` |
| OP-07 | `POLICY_BLOCKED` (tham số UX) | Quyền nguồn, dedup, Quiet Hours, stale CTA theo `DEC-07` (`AC-M09-33/36/38/39`, `AC-M10-60/62/65`) | Ngưỡng gộp thông báo, thời gian hết hiệu lực, preview màn hình khóa và kênh push/email ngoài P0 |
