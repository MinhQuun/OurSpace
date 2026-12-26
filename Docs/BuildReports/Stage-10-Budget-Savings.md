# Stage 10 · M07 Budget & Savings

**IN_PROGRESS** · [Ma trận nghiệm thu](../ReviewFindings/Stage-10-P0-Gap-Audit.md) · Bắt đầu trên nền `f3bedf2ca27795d5f5dc6ea1e69823869d6e1a6a` (Stage 09 chờ duy nhất `OS-6B1VD9`). Chỉ dùng dữ liệu synthetic/local. Dừng tại Stage 10.

## 10.00 · Khảo sát, phạm vi và chính sách

- Đã xác minh `HEAD == origin/master == f3bedf2ca27795d5f5dc6ea1e69823869d6e1a6a`, Stage 09 đạt `14/15` task done (Quality #790 PASS trên `e9aae0e4`), duy nhất `OS-6B1VD9` bị chặn bởi phụ thuộc Savings Goal M07.
- Giữ nguyên worktree sẵn có (`OS-38GJQH`..`OS-QGNCJR`, `0358_budget_savings_funds.sql`, `src/modules/budget-savings/*`, tích hợp M06/M04).
- Áp dụng **DEC-03** (trong cửa sổ 30 ngày Frozen/Disconnecting chỉ cho allowlist đối soát nghĩa vụ đã Confirmed trước Frozen, chặn nghĩa vụ chung mới) và **DEC-04** (`numeric` chính xác, sự kiện điều chỉnh giữ nguyên gốc, đồng thuận 2 bên cho FX/phần dư).
- Gắn **`POLICY_BLOCKED`** trung thực cho:
  - **OP-03**: quyền đọc/xuất/đối soát nợ cũ sau cửa sổ 30 ngày (`closed`/tài khoản `deleted`) — khóa fail-closed.
  - **OP-04**: quy ước mặc định toàn hệ thống về minor units, tự gán bên chịu phần dư khi không chọn tay, độ chính xác/làm tròn FX chuẩn — bắt buộc xem trước và chọn tường minh.

## 10.01 · Money Spaces, ACL nền tảng, Savings Goals và hợp đồng M06 (`OS-6B1VD9`)

**Tasks:** `OS-38GJQH` (phần nền Money Spaces & ACL), `OS-83TC50` (`P0-M07-07`), `OS-6B1VD9` (Stage 09 M06 Savings — chờ review độc lập + Quality CI để đóng).

- **Migration `db/migrations/0358_budget_savings_funds.sql`**:
  - Thêm `budget_savings.spaces` (Private mặc định; chia sẻ Space không tự chia sẻ quỹ/chi tiêu bên trong theo `BR-M07-03`, `FN-08`, `AC-M07-70`), gắn `space_id` tùy chọn vào `budget_savings.funds`.
  - Thêm trạng thái `cancelled` cho `funds`, cột `reverses_movement_id` cho `movements`, thao tác `space.create`/`space.grant`/`space.revoke`/`space.archive` và `fund.correct_movement`.
  - Trả `fundId` trong `budget_savings.summary(f)` / `view=progress` chỉ khi caller có quyền đọc quỹ (trả `null` khi không có quyền) để M06/M04 gỡ đúng liên kết; hỗ trợ 1 quỹ gắn nhiều Goal/Trip mà không nhân đôi số dư (`BR-M06-49`, `EX-M06-32`, `AC-M07-58..59`).
  - Trả `contributorTotals` (`D21`, `AC-M07-57`, kèm nhãn không suy quyền sở hữu) và `commandId` duy nhất cho `history`.
  - Bật RLS + FORCE RLS + `REVOKE ALL FROM PUBLIC`, không tạo hàm `SECURITY DEFINER` trong `budget_savings`, bọc `GRANT ... TO ourspace_runtime` trong `IF EXISTS`.
- **UI & tích hợp**: hoàn thiện `src/modules/budget-savings/` (`workspace.tsx`, `linked-progress.tsx`, `model.ts`, `workspace.module.css`) — điều hướng `Our Money`, Money Spaces, đảo biến động confirmed có lý do, tính progress bar bằng `BigInt` an toàn, gỡ liên kết chính xác bằng `fundId`. Tích hợp vào `GoalPanel` (M06) và tab budget của `TripWorkspace` (M04).
- **Bằng chứng kiểm thử local (26/12/2026)**:
  - Migration `0358` fresh 2 lượt trên `ourspace_m07_1001a`: **359 migration** (5,00 s). Nâng cấp từ `ourspace_m06_0908a` 2 lượt: **359 migration** (2,61 s), giữ nguyên ID tài khoản.
  - `npm run lint`: **PASS** (exit 0).
  - `npm run typecheck`: **PASS** (exit 0).
  - `npm test`: **393/393** (65/65 tệp, 3,19 s).
  - `npm run test:requirements`: **18/18** (0,783 s).
  - `npm run build`: **PASS** (138 routes, 13 s).
  - PostgreSQL tích hợp chọn lọc (`budget_savings` 4/4 gồm Money Spaces ACL, M06 S04/S08/Trip link, `GS-06`, precision `9007199254740993`, concurrent withdrawal race & Frozen block; `bucket_list` 11/11; `test_m05_cross_module_contracts` 1/1; `test_m04_trip_lifecycle_privacy_duplicate_and_reschedule` 1/1): **17/17 PASS** (16/17 lượt `task-107` 281,086 s + 1/1 sau sửa helper `self.write('trip.save', ...)` 19,730 s).
  - Playwright E2E desktop + mobile trên `ourspace_m07_1001a`: **52/52 PASS** (26 desktop + 26 mobile: 50/52 lượt đầu + 2/2 sau sửa strict locator `savings.spec.ts` trong 5,2 s; gồm M06 S04, S08, Money Spaces ACL, retry mất phản hồi, toàn bộ M06 và M05 contracts).
- **Trạng thái commit/push**: Commit `cd85e1a9cccf31ddefeed870f583903d4c94b5f1` (`feat(m07): add money spaces, savings goals and M06 savings contract`, `Stage: 10.01`). **PUSHED** — `git rev-parse HEAD` và `git ls-remote --heads origin master` trùng SHA trên. Chưa review độc lập, chưa dispatch Quality CI (sẽ thực hiện ở Mốc 10.06 với timer 30 phút theo chỉ đạo người dùng).
- **Bước tiếp theo**: Mốc 10.02 — Expense Ledger, multi-payer, Categories, M02 receipts, 4-way Split & versioned approval (`OS-08NKQK`, `OS-31WKBD`).

## 10.02 · Expense Ledger, Multi-payer, Categories, M02 Receipts, 4-way Split & Versioned Approval

**Tasks:** `OS-08NKQK` (`P0-M07-02`), `OS-31WKBD` (`P0-M07-03`).

- **Migration `db/migrations/0359_budget_savings_expenses_splits.sql`**:
  - Giữ tương thích ngược 100% với M03 (`0336`/`0339`/`0340`) và M04 (`0344`/`0345`/`0347`).
  - Mở rộng `expenses.status` thêm `rejected`, thêm `space_id`, `category_id`, `split_method`, `split_config`, `receipt_media_id`, `updated_at`, `confirmed_at`, `confirmed_before_frozen`.
  - Thêm `budget_savings.categories` (9 danh mục hệ thống + danh mục riêng, cấm xóa danh mục đang dùng), `budget_savings.expense_approvals` (versioned, chặn duyệt thay `AC-M07-75`).
  - Mở rộng `media_library.media_usage_links` hỗ trợ `M07` / `receipt` giữ nguyên ACL M02 độc lập (`AC-M07-72`, `EX-M07-44`).
  - `budget_savings.compute_split`: tính exact numeric/minor units cho Equal/Fixed/Percentage/Weighted; khi có phần dư (vd `101001 VND / 2`), bắt buộc preview và chọn tường minh `remainderAssignee` (**OP-04 fail-closed**). Sửa lỗi định dạng `round(..., scale)` tránh scale 20 của `power(10::numeric, 0)`.
  - Sửa tên biến PL/pgSQL (`p_label`, `p_reason`) tránh trùng cột bảng.
- **Code & UI**: thêm `src/modules/budget-savings/expenses/split.ts`, `split.test.ts`, `expenses-panel.tsx`, cập nhật `workspace.tsx` (tab `Quỹ tiết kiệm` / `Chi tiêu & Chia tiền`) và `model.ts`.
- **Bằng chứng kiểm thử local (26/12/2026)**:
  - Migration `0359` fresh 2x (`ourspace_m07_1002a`): **360 migration** (6,57 s); upgrade từ `ourspace_m07_1001a` 2x: **360 migration** (1,87 s). Re-verify sau sửa `round(..., scale)` trên `ourspace_m07_1002b`.
  - `npm run lint`: **PASS**; `npm run typecheck`: **PASS**; `npm test`: **397/397** (66 tệp); `npm run test:requirements`: **18/18**; `npm run build`: **PASS** (138 routes).
  - PostgreSQL: `test_m07_expenses_payers_splits_approvals_and_receipt_acl` **PASS** (9,038 s; gồm GS-01, GS-02, GS-07 `50501+50500`, GS-11, GS-12, M02 private receipt hidden, stale approval & reject), cộng 4/4 hồi quy (`Money Spaces`, `M02 media_usage_links`, `M03 visits_history`, `M04 trip_lifecycle`).
  - Playwright desktop + mobile `e2e/budget-savings/`: **8/8 PASS** (`savings.spec.ts` 6/6 + `expenses-splits.spec.ts` 2/2 trong 4,8 s).
- **Trạng thái commit/push**: Commit `4d6a639cf0e65f155451171d84a2a3c4db776cd1` (`feat(m07): add expense ledger, multi-payer, 4-way split and versioned approvals`, `Stage: 10.02`). **PUSHED** — `HEAD == origin/master`.
- **Bước tiếp theo**: Mốc 10.03 — Shared Balances, Partial Settlement, Refund, Adjustment & Void (`OS-RKVTQ4`, `OS-DZWA3B`).

## 10.03 · Shared Balances, Partial Settlement, DEC-03/OP-03, Refund, Adjustment & Void

**Tasks:** `OS-RKVTQ4` (`P0-M07-04`), `OS-DZWA3B` (`P0-M07-05`).

- **Migration `db/migrations/0360_budget_savings_settlements_refunds.sql`**:
  - Tạo `settlements` (có cột cross-currency cho 10.04), `expense_refunds`, `expense_adjustments`, `obligation_approvals` (RLS + FORCE RLS + `REVOKE ALL FROM PUBLIC`).
  - `check_space_policy`: DEC-03 cho phép đối soát nghĩa vụ cũ đã Confirmed trong 30 ngày Frozen/Disconnecting; **OP-03 fail-closed** sau 30 ngày hoặc khi `closed`.
  - `compute_balances`: giữ cả dòng chi tiết hai chiều và tính net theo từng currency (`GS-03`, `GS-04`, `GS-05`), không cộng chéo ngoại tệ, không lộ khoản Private.
  - `settlement.confirm` chỉ cho phép `receiver_id` (chặn sender tự xác nhận); hỗ trợ `reject`/`dispute`/`cancel`/`reverse` có lịch sử; `duplicateWarning` cảnh báo trùng (`EX-M07-21`); `expense.void` chặn xóa Expense đã có confirmed settlement (`AC-M07-78`).
  - `refund.create`/`approve`/`reject` và `adjustment.create`/`approve`/`reject`: giữ bản gốc, tạo bản ghi điều chỉnh có ngày phát sinh riêng (`DEC-04.A5`), cập nhật `netAmount` và `refundStatus` tách riêng khỏi `status`.
  - Đã sửa thứ tự ghi `app_internal.audit_events` sau `command_receipts` và đổi tên biến PL/pgSQL `p_target_id` tránh trùng cột `obligation_approvals.target_id`.
- **UI**: thêm `src/modules/budget-savings/settlements/settlements-panel.tsx`, nối tab `Đối soát & Hoàn tiền` trong `workspace.tsx`.
- **Bằng chứng kiểm thử local (26/12/2026)**:
  - Migration `0360` fresh 2x (`ourspace_m07_1003a`, `ourspace_m07_1003b`): **361 migration** (3,80 s); upgrade từ `ourspace_m07_1002b` 2x: **361 migration** (1,83 s).
  - `npm run lint`: **PASS**; `npm run typecheck`: **PASS**; `npm test`: **397/397**; `npm run build`: **PASS** (138 routes).
  - PostgreSQL: `test_m07_gs03_gs04_gs05_settlements_refunds_race_and_op03` **PASS** (12,006 s; gồm `GS-03`, `GS-04`, idempotency `GS-10`, race double-confirm chỉ 1 thắng, void guard, reversal, `GS-05` `netExpense=500000` & `A→B 50000`, Frozen 30d legacy vs >30d `policy_blocked: OP-03`, unsettled void).
  - Playwright desktop + mobile `e2e/budget-savings/settlements-refunds.spec.ts`: **2/2 PASS** (14,0 s).
- **Trạng thái commit/push**: Commit `dd3c3a46a3c4fb8531c36571829b26c152a518d4` (`feat(m07): add shared balances, partial settlements, refunds and adjustments`, `Stage: 10.03`). **PUSHED** — `HEAD == origin/master`.
- **Bước tiếp theo**: Mốc 10.04 — Budgets & Alerts, Recurring Candidates, Multi-currency & FX Snapshots (`OS-PMFGKG`, `OS-TZXJPF`, `OS-2K2ND7`).

## 10.04 · Ngân sách, kỳ dự kiến và tỷ giá thủ công · 27/12/2026

Mốc này gắn với OS-PMFGKG, OS-TZXJPF và OS-2K2ND7. Cả ba đang chờ review. Migration `0361_budget_savings_budgets_recurring_fx.sql` bổ sung bốn phạm vi ngân sách, chốt kỳ, ngưỡng tùy chỉnh, quy tắc và kỳ dự kiến, tỷ giá nhập tay và đối soát khác tiền tệ. API `/api/budget-savings?view=workspace` đọc cùng một snapshot PostgreSQL cho các tab. Các màn hình nằm ở `planning/planning-panel.tsx` và `settlements/settlements-panel.tsx`.

- Tách số liệu theo currency, chỉ cộng phần chuyển đổi khớp chính xác. Nếu cần làm tròn thì hiển thị phần dư và giữ tổng quy đổi chưa hoàn chỉnh. Với đối soát khác tiền tệ, phạm vi đã thử là trả theo đồng tiền nợ, nhận bằng ngoại tệ khác và hai người đồng ý số nhận, phí, tỷ giá. OP-04 chưa duyệt quy ước làm tròn và độ chính xác FX chung. OP-03 chưa duyệt quy trình sau Closed/Delete.
- Đã sửa test thiếu phiên xác thực, lỗi trùng tên SQL khi kiểm tra người tham gia và cảnh báo sai sát 100%. Lượt lỗi HTTP 503 đạt 18/20. Sau sửa, `npx playwright test --config playwright.media.config.ts e2e/budget-savings/ e2e/bucket-list/recovery.spec.ts e2e/food-places/trip-expense.spec.ts --project=desktop --project=mobile --reporter=list` trên `ourspace_m07_1004e` đạt 20/20 (10 desktop + 10 mobile, 54,8 s, không bỏ qua).
- Migration mới chạy hai lần, 362 mục trong history. Kiểm tra nâng cấp từ 0360 trên DB synthetic riêng giữ 2 ID tài khoản (361 → 362, 9,984 s). PostgreSQL chuyên biệt `-k test_m07_gs08 -k test_m07_planning -k test_m07_fx_agreement` đạt 3/3 trong 39,379 s, gồm GS-08, GS-09, cạnh tranh cùng kỳ, lịch tháng nhuận, ranh giới ngày tại Pacific/Kiritimati, phiên bản cũ, xác nhận FX hai bên và retry. Hồi quy chọn lọc 14/14 trong 234,389 s.
- `npm run lint` và `npm run typecheck` đạt. `npm test` 397/397 (66 tệp, 5,89 s), `npm run test:requirements` 18/18 (2,179 s), `npm run build` đạt (17,36 s).
- Tự kiểm tra tại local. Chưa có review độc lập hay Quality cho M07. Chưa tính đủ 12 GS trước khi chạy lại với đúng dữ liệu và đối chiếu phục hồi. OS-6B1VD9 giữ in-review.
- Tiếp theo 10.05 · OS-ZTMY8Q, OS-QGNCJR. Kiểm tra tìm kiếm, báo cáo theo kỳ, xuất theo quyền, Trash/Restore, phục hồi dữ liệu mẫu, truy vết và các khoảng trống còn lại.
