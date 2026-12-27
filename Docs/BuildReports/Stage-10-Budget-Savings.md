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
- Commit `1b940090bef26d7348bc93a65c9370e480703dd4` · 10.04. Đã kiểm tra định dạng, staged diff, 18 tệp bằng inspect và sensitive_filename trong scripts/audit_repository.py. Không có phát hiện. Lượt PostgreSQL sau cùng `python -X utf8 scripts/integration_db.py -k test_m07 -k test_m03_trip_and_expense -k test_m04_checklist_progress -k test_m04_sources_opt -k test_m05_cross_module -k test_m06_recovery -k test_m06_linked_place` đạt **15/15** trong 223,653 s. Chưa chạy Quality trên SHA này.
- **PUSHED** · `git rev-parse HEAD` và `git ls-remote --heads origin master` cùng trả `1b940090bef26d7348bc93a65c9370e480703dd4`.

## 10.05 · Báo cáo, quyền xuất dữ liệu và phục hồi · 27/12/2026

OS-ZTMY8Q và OS-QGNCJR · Migration `0362_budget_savings_reporting_recovery.sql`. Tab Báo cáo & Khôi phục lọc theo nội dung, ngày, danh mục, chuyến đi, tiền tệ và trạng thái. Số gốc, biến động trong kỳ và số ròng hiện tại tách riêng theo đồng tiền. Số liệu từ API `/api/budget-savings?view=workspace`. Thao tác xóa giữ ID và nguồn, đồng bộ thùng rác M10 trong 720 giờ. Khôi phục riêng tư. Khoản có nghĩa vụ chung đã xác nhận, hoàn tiền, điều chỉnh hoặc đối soát phải xử lý qua quy trình tài chính.

- `export.permission` gắn quyền riêng vào grant hiện tại. `export.create` chỉ giữ dấu kiểm tra của từng bản ghi. `view=download` dựng lại theo phiên, quyền và dữ liệu hiện tại. Khi dấu kiểm tra thay đổi, người dùng phải tạo yêu cầu mới. CSV UTF-8 có BOM, các mảng lưu trong ô JSON. JSON dùng schema `ourspace.m07.v1`. Hai định dạng không bao gồm chứng từ hay ID tài khoản. Xuất theo phạm vi riêng hoặc chung, không áp dụng bộ lọc màn hình. Đây là lựa chọn triển khai theo OPEN-M07-11, không chốt OP-03/04.
- Sửa lỗi thứ tự định nghĩa hàm, thiếu ID trong audit và mã lỗi khi quyền thay đổi. Sau sửa, `python -X utf8 scripts/integration_db.py -k test_m07_export` đạt 1/1 trong 14,691 s. DB synthetic `ourspace_m07_1005b` chạy migration hai lần, 363 mục. Bản sao nâng cấp `ourspace_m07_upgrade_1005b` từ 0361 chạy hai lần, giữ 14 ID khoản chi, 362 → 363 mục trong 3,057 s.
- `npm run lint`, `npm run typecheck`, `npm run build` đạt (build 14,934 s). `npm test` 400/400, 68 tệp, 4,96 s. `npm run test:requirements` 18/18, 1,771 s.
- Playwright mới ban đầu 2/4 do locator khớp cả phần thông báo định tuyến Next.js. Giới hạn trong vùng main, chạy lại 4/4 trong 10,4 s. `npx playwright test --config playwright.media.config.ts e2e/budget-savings/ e2e/bucket-list/recovery.spec.ts e2e/food-places/trip-expense.spec.ts --project=desktop --project=mobile --reporter=list` đạt **24/24**, 12 desktop và 12 mobile, 1,1 phút. Có thử mất phản hồi sau khi đã ghi, gửi lại cùng ID, tải tệp và thu hồi khi tab còn mở.
- Tự rà, chưa có review độc lập. [REV-0080–0082](../ReviewFindings/History/2026-12-27.md) còn mở. Mốc tiếp theo sửa quyền, đồng thuận, số tiền còn lại và cập nhật chi ròng M03/M04. Quality chưa chạy cho M07. OS-6B1VD9 chờ review và Quality.
- `python -X utf8 scripts/integration_db.py -k test_m07 -k test_m03_trip_and_expense -k test_m04_checklist_progress -k test_m04_sources_opt -k test_m05_cross_module -k test_m06_recovery -k test_m06_linked_place` đạt **28/28**, 387,561 s, không bỏ qua. `scripts/integration_cases/budget_savings_recovery.py` kiểm tra đủ GS-01–12. Mỗi bộ có DB riêng, đối chiếu truy vấn A/B sau reload và sau `pg_dump --format=custom` → `pg_restore --single-transaction` vào DB khác. So sánh 100% dòng của các bảng budget_savings cùng ID, tham chiếu Trip, resource, grant, receipt lệnh, audit, thùng rác và yêu cầu xuất. Không ghi dump ra đĩa. GS-10 phát lại ba lệnh sau phục hồi, không thêm dòng. Bổ sung xác minh ngày hoàn 01/01/2027 riêng GS-05, chạy lại `-k test_m07_recovery_gs05` đạt 1/1 trong 15,501 s.
- Commit `22e017bb373d0f407e1169fd258876cd1247d652` · 10.05. Đã rà D.1.2 và `git log -1 --format=%B`. Staged diff 23 tệp không có phát hiện secrets. `python -X utf8 scripts/audit_repository.py` rà 7.544 blob lịch sử, không có phát hiện tự động, nêu 3 tham chiếu ảnh/video cũ cần kiểm tra thủ công ngoài diff này. OS-ZTMY8Q chờ review, OS-QGNCJR đang thực hiện. Chưa chạy Quality trên SHA này.
- **PUSHED** · Đối chiếu `git rev-parse HEAD` và `git ls-remote --heads origin master` cùng trả `22e017bb373d0f407e1169fd258876cd1247d652`. Tiếp theo 10.06, REV-0080 và REV-0081.

## 10.06 · Bảo vệ nghĩa vụ, sửa khoản chi và duyệt điều chỉnh · 27/12/2026

OS-08NKQK, OS-31WKBD, OS-RKVTQ4, OS-DZWA3B · 0363 lưu bản trước sửa, kiểm tra cặp tài khoản, bảo vệ approval và thông tin chứng từ, tính phần còn lại trên từng khoản. Việc phân bổ điều chỉnh yêu cầu khai báo người trả chênh lệch. PostgreSQL kiểm tra lại grant, quyền, phiên bản và số tiền trước khi xác nhận. UI trong `expenses-panel.tsx`, `expense-links.tsx`, `settlements-panel.tsx` và `change-form.tsx`. REV-0080 và REV-0081 chờ review độc lập. Chưa đóng task.

- `python -X utf8 scripts/integration_db.py` với nhóm sửa/duyệt, hoàn tiền và GS-05 đạt 4/4 trong 59,660 s. Nhóm `-k test_m07_outstanding -k test_m07_adjustment_refund -k test_m07_gs03 -k test_m07_fx_agreement -k test_m07_recovery_gs04 -k test_m07_recovery_gs05` đạt 6/6 trong 88,583 s. Có thử khoản xác nhận sau mốc Frozen bị từ chối, khoản trước Frozen, xác nhận cạnh tranh và hết cửa sổ 30 ngày. `-k test_m07_expense_validation` đạt 1/1 trong 14,416 s.
- Migration 2 lần trên DB mới `ourspace_m07_1006a` đạt 364 mục. Từ bản sao 0362 lên 0363 hai lần trong 3,064 s, đối chiếu giữ 32 ID. `npm run lint` đạt sau khi dời truy cập ref từ lúc render sang nút sửa. `npm run typecheck` đạt, `npm test` 400/400 (5,80 s), `npm run test:requirements` 18/18 (1,903 s), `npm run build` đạt trong 20,654 s.
- `financial-guards.spec.ts` lần đầu 0/2 do locator không khớp ô chọn khoản chi gốc. Sau sửa 2/2 trong 13,4 s. `npx playwright test --config playwright.media.config.ts e2e/budget-savings/ e2e/bucket-list/recovery.spec.ts e2e/food-places/trip-expense.spec.ts --project=desktop --project=mobile --reporter=list` đạt **26/26** (13 desktop, 13 mobile, 1,3 phút). Không bỏ qua kịch bản nào.
- [Quality #791](https://github.com/MinhQuun/OurSpace/actions/runs/52040645846) được dispatch một lần trên `22e017bb373d0f407e1169fd258876cd1247d652` cho mốc tích hợp 10.05: **PASS cả 3 job** (`postgres` 30m 54s, `application` 23m 39s, `verify` 3s, tổng 31m 3s; `application` xác nhận Vitest 68 tệp / 400/400). Cần gate mới cho các thay đổi sau 10.05. Tiếp theo 10.07 · REV-0082, M03 và M04. OP-03 và OP-04 chưa có quyết định mới.
- Lượt cuối `python -X utf8 scripts/integration_db.py -k test_m07 -k test_m03_trip_and_expense -k test_m04_checklist_progress -k test_m04_sources_opt -k test_m05_cross_module -k test_m06_recovery -k test_m06_linked_place` đạt 31/31 (516,538 s), gồm 12 bộ GS sau phục hồi. Bài kiểm tra dữ liệu thiếu và hoàn toàn phần chạy riêng 1/1. Sau khi sửa ref, `npm run typecheck` và `npm test` đạt lại 400/400 (5,56 s).
- Commit `e999af540307ecce787f94d5eb3609b1fc466329` · 10.06. Kiểm tra `git log -1 --format=%B`, D.1.2, diff và secrets đạt, 22 tệp. Tự rà tại local, vẫn chờ review độc lập và Quality trên source mới. REV-0082 đang mở.
- **PUSHED** · HEAD và origin/master cùng là `e999af540307ecce787f94d5eb3609b1fc466329` theo `git rev-parse HEAD` và `git ls-remote --heads origin master`.

## 10.07 · Số ròng Visit và Trip · 27/12/2026

OS-08NKQK và OS-PMFGKG. REV-0082 đã sửa tại 0364, chờ review độc lập. Một khoản qua Visit, Trip, Activity và Booking tính một lần. Tổng chi đổi đúng khi hoàn tiền và điều chỉnh. Nguồn đã xóa không làm mất khoản chi, quyền nguồn không mở dữ liệu riêng. Tạo từ Visit và Trip từ chối số lẻ VND/JPY, lưu thời điểm xác nhận.

- `python -X utf8 scripts/integration_db.py -k test_m07_net_m03 -k test_m07_trip_visit -k test_m03_trip_and_expense -k test_m03_discovery_visible_spending -k test_m04_sources_opt -k test_m04_checklist_progress` đạt 6/6 trong 75,183 s. Migration 2 lần trên DB mới `ourspace_m07_1007a` có 365 mục, nâng cấp bản sao 0363 lên 0364 hai lần giữ 26/26 ID (3,581 s).
- `npm run lint` đạt (50,823 s), `npm run typecheck` đạt (10,666 s), `npm test` 400/400 (5,39 s), `npm run test:requirements` 18/18 (1,722 s), `npm run build` đạt (15,926 s).
- `npx playwright test --config playwright.media.config.ts e2e/budget-savings/ e2e/bucket-list/recovery.spec.ts e2e/food-places/trip-expense.spec.ts e2e/travel-planner/preparation.spec.ts e2e/travel-planner/source-links.spec.ts --project=desktop --project=mobile --reporter=list` đạt **34/34** trong 1,6 phút (17 desktop, 17 mobile). Bao gồm S04/S08, retry Visit, ước tính Trip và khoản chi riêng. Quality #791 chỉ áp dụng cho 10.05. Tiếp theo 10.08 kiểm tra vòng đời quỹ và quyền Budget.
- Commit `1a2d0c73480954079e883705d9896ea945908e62` · 10.07. Rà `git log -1 --format=%B` và D.1.2 đúng mẫu, 12 tệp, không phát hiện secrets. Tự rà local, OS-08NKQK và OS-PMFGKG chờ review độc lập và CI mới.
- **PUSHED** · `git rev-parse HEAD` và `git ls-remote --heads origin master` cùng trả `1a2d0c73480954079e883705d9896ea945908e62`.

## 10.08 · Phạm vi ngân sách chung và vòng đời quỹ tiết kiệm · 27/12/2026

OS-PMFGKG, OS-83TC50, OS-38GJQH · Migration `0365_budget_savings_shared_budget_scope.sql` bảo đảm `budget_savings.budget_usage` khi ngân sách có grant chia sẻ (`shared_space`) chỉ tính khoản chi được chia sẻ trong cùng couple space (`BR-M07-39`), không lộ chi tiêu Private của hai bên và kiểm tra lại ACL các khoản `pendingIds` trước khi trả `closedSnapshot`. UI `planning-panel.tsx` bổ sung bộ lọc trạng thái (`active`/`closed`/`archived`), giải thích rõ ngân sách chung/riêng, liên kết quản lý quyền M10, danh sách khoản chi đã xác nhận và nút lưu trữ ngân sách đã chốt kỳ.

- Migration `0365`: `ourspace_m07_1008a` (fresh, **366** mục) và `ourspace_m07_upgrade_1008a` (nâng từ `ourspace_m07_1007a`, **365 → 366** mục, giữ nguyên **70** tài khoản).
- `npm run lint`: **PASS** (exit 0); `npm run typecheck`: **PASS** (exit 0); `npm test`: **400/400** (68 tệp, 3,23 s); `npm run test:requirements`: **18/18** (0,790 s); `npm run build`: **PASS** (138 routes, 11 s).
- PostgreSQL `python -X utf8 scripts/integration_db.py -k test_m07_shared_budget -k test_m07_fund_contributors -k test_m07_gs08 -k test_m07_planning -k test_m07_savings_m06`: **5/5 PASS** (66,322 s), gồm `BR-M07-39` ngân sách chung + thu hồi quyền `pendingIds`, `AC-M07-54` vượt mục tiêu, `AC-M07-57` đóng góp A/B, `AC-M07-60` lưu trữ quỹ giữ lịch sử và `EX-M07-38` chặn xóa quỹ có biến động.
- Playwright desktop + mobile trên `ourspace_m07_1008a`: `npx playwright test --config playwright.media.config.ts e2e/budget-savings/budgets-recurring-fx.spec.ts e2e/budget-savings/savings.spec.ts e2e/bucket-list/recovery.spec.ts --project=desktop --project=mobile --reporter=list`: **18/18 PASS** (9 desktop + 9 mobile, 54,1 s, 0 fail, 0 skip).
- Xác nhận [Quality #791](https://github.com/MinhQuun/OurSpace/actions/runs/52040645846) (cho SHA 10.05 `22e017bb`) đã **PASS cả 3 job** (`postgres` 30m 54s, `application` 23m 39s, `verify` 3s, tổng 31m 3s). Chưa chạy review độc lập và chưa chạy Quality cho `10.06–10.08`.
- Tiếp theo: 10.09 kiểm kê các dòng `"Chưa xác minh"` còn lại trong ma trận, sau đó review độc lập M07 và dispatch Quality cuối.
