# Stage 10 · M07 Budget & Savings

**DONE** · [Ma trận nghiệm thu](../ReviewFindings/Stage-10-P0-Gap-Audit.md) · **10/10 nhóm P0, 11/11 task `done`, 12/12 Golden Datasets PASS.** Source CI cuối (10.11): `6beba65c0dd5401a13eb6dc3b380fff042684016` (`M07 Independent Reviewer` **`ACCEPT`**, **[Quality #793](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207) PASS cả 3 job**). `OP-03` & `OP-04` đã chốt theo ủy quyền PO (27/12/2026). Stage 09 (`OS-6B1VD9`) = **`DONE`**. Chỉ dùng dữ liệu synthetic/local. Dừng tại Stage 10.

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
- Commit `f54c2cb5845ac61761c5e41f5d159aa428dedc50` · 10.08. Rà `git log -1 --format=%B`, D.1.2, 14 tệp, không phát hiện secrets.
- **PUSHED** · `git rev-parse HEAD` và `git ls-remote --heads origin master` cùng trả `f54c2cb5845ac61761c5e41f5d159aa428dedc50`.
- Tiếp theo: 10.09 bổ sung kiểm thử tường minh cho các dòng `"Chưa xác minh"` còn lại trong ma trận, sau đó review độc lập M07 và dispatch Quality cuối.

## 10.09 · Đóng khoảng trống kiểm thử ma trận M07 · 27/12/2026

OS-QGNCJR · Chỉ bổ sung kiểm thử tích hợp PostgreSQL `test_m07_categories_duplicates_fx_immutability_and_non_cascade` trong `scripts/integration_cases/budget_savings.py` (không đổi source/migration). Kiểm chứng tường minh:
- `FN-16`: `category.create`/`rename`/`remap`/`archive`, từ chối nhãn rỗng, từ chối sửa danh mục built-in hoặc của partner.
- `BR-M07-15`: `expense.void` và `expense.trash` không xóa dây chuyền Visit (M03) hay Trip (M04).
- `EX-M07-47`: 2 phiên A/B sửa Split cùng version — chỉ 1 thắng, bên còn lại nhận `stale version`.
- `BR-M07-20`, `EX-M07-21`, `EX-M07-12`, `BR-M07-69`: tách `payments` vs `allocations`; 2 settlement trùng ngày/tiền trả `duplicateWarning=true` mà không tự gộp; chặn đổi payer sau khi đã có settlement (`conflict: adjustment required`); ghi nhận `app_internal.audit_events`.
- `EX-M07-42`: cập nhật snapshot tỷ giá `fx.save` không làm thay đổi settlement khác tiền tệ đã xác nhận.
- Kiểm thử: `python -m py_compile scripts/integration_cases/budget_savings.py` **PASS**; `python -X utf8 scripts/integration_db.py -k test_m07_categories_duplicates_fx_immutability_and_non_cascade`: **1/1 PASS** (11,725 s). Không còn dòng `"Chưa xác minh"` nào trong [ma trận](../ReviewFindings/Stage-10-P0-Gap-Audit.md).
- Commit `5f1ecc48b35290b0b614eb41b355c5f0d1e6f3e7` · 10.09. Rà `git log -1 --format=%B`, D.1.2, 4 tệp, không phát hiện secrets.
- **PUSHED** · `git rev-parse HEAD` và `git ls-remote --heads origin master` cùng trả `5f1ecc48b35290b0b614eb41b355c5f0d1e6f3e7`.
- Tiếp theo: Review độc lập chỉ đọc M07 (`M07 Independent Reviewer`) trên `f3bedf2c..5f1ecc48`, sau đó dispatch Quality gates cuối với timer 30 phút.

## 10.10 · Sửa phát hiện review độc lập (`M07-NEW-01`, `M07-NEW-02`, `M07-NEW-05`, `M07-NEW-06`) · 27/12/2026

OS-QGNCJR, OS-38GJQH, OS-83TC50 · `M07 Independent Reviewer` (`f3bedf2c..5f1ecc48`) xác nhận **`REV-0080..0082` đều `VERIFIED_FIXED`**, **`OS-6B1VD9` = `ACCEPT`**, và yêu cầu sửa 2 lỗi `MEDIUM` chặn P0 (`M07-NEW-01`, `M07-NEW-02`) cùng 4 lưu ý `LOW` (`M07-NEW-03..06`).

- **Migration `0366_budget_savings_review_fixes.sql`**:
  - `M07-NEW-01`: bọc `budget_savings.change_expense` chặn `expense.receipt.unlink` khi caller không có quyền đọc `receipt_media_id`.
  - `M07-NEW-02`: thêm partial unique index `movements_single_reversal` trên `(reverses_movement_id) WHERE decision IN ('pending','confirmed')` và guard trong `budget_savings.change_fund` (`fund.correct_movement`, `fund.confirm`), trả `conflict: movement already reversed`.
  - `M07-NEW-05`: khóa `account_platform.resources FOR UPDATE` trước khi gọi `change_settlement_0363` ở `settlement.create` khi có `expenseId`.
  - `M07-NEW-06`: hiển thị `adjusted` trong `FundCard` (`src/modules/budget-savings/workspace.tsx`) khi khác `"0"`.
- **Kiểm thử local**:
  - Migration `0366` fresh `ourspace_m07_1010a`: **367** mục (4,20 s); nâng cấp từ `ourspace_m07_1008a`: **366 → 367** mục, giữ nguyên **38** tài khoản (2,11 s).
  - `npm run lint`: **PASS**; `npm run typecheck`: **PASS**; `npm test`: **400/400** (68 tệp); `npm run test:requirements`: **18/18**; `npm run build`: **PASS** (138 routes, tổng 43 s).
  - PostgreSQL: `test_m07_review_fixes_receipt_unlink_and_single_reversal` **1/1 PASS** (9,392 s) + 4/4 hồi quy (`test_m07_expenses_payers`, `test_m07_fund_contributors`, `test_m07_outstanding_and_frozen_cutoff`, `test_m07_savings_m06` PASS).
  - Playwright desktop + mobile (`savings.spec.ts`, `expenses-splits.spec.ts`) trên `ourspace_m07_1010a`: **10/10 PASS** (26,2 s, 0 fail, 0 skip).
- Commit `43ef16ac0e81430a31058a00b500c807d744376c` · 10.10. Rà `git log -1 --format=%B`, D.1.2, 7 tệp, không phát hiện secrets.
- **PUSHED** · `git rev-parse HEAD` và `git ls-remote --heads origin master` cùng trả `43ef16ac0e81430a31058a00b500c807d744376c`.
- **`M07 Independent Reviewer` xác minh lại `43ef16ac` (`0366`)**: **`REV-0080..0082` và `M07-NEW-01/02/05/06` đều `VERIFIED_FIXED`**; **`OS-6B1VD9` = `ACCEPT`**; **Stage 10 / M07 = `ACCEPT`** (0 `CRITICAL`, 0 `HIGH`, 0 `MEDIUM` chặn P0; còn `M07-NEW-03/04` mức `LOW`).
- **[Quality #792](https://github.com/MinhQuun/OurSpace/actions/runs/52050660507)**: **PASS cả 3 job** trên exact `master` SHA `43ef16ac0e81430a31058a00b500c807d744376c` (tổng **22m 19s**):
  - [postgres](https://github.com/MinhQuun/OurSpace/actions/runs/52050660507/job/160940695565): **PASS** (22m 11s) — toàn bộ `npm run test:db` + M08 Secret Surprise.
  - [application](https://github.com/MinhQuun/OurSpace/actions/runs/52050660507/job/160940695212): **PASS** (20m 16s) — lint, typecheck, Vitest **400/400** (68/68 tệp), requirements, recovery artifact, `audit_repository.py`, `npm audit`, build, general E2E, M05/M01 recovery, Photobook/Diary/Calendar/Food/Travel/Bucket List + Budget & Savings desktop/mobile E2E, `test:database` **8/8**, `test:auth-env`, `test:auth` **17/17**, `test:auth-http`.
  - [verify](https://github.com/MinhQuun/OurSpace/actions/runs/52050660507/job/160948046372): **PASS** (2s).
- **Chốt trạng thái (27/12/2026)**:
  - **Stage 09 / `OS-6B1VD9` = `DONE`** (15/15 task, 8/8 P0, S01–S08 PASS).
  - **Stage 10 / M07 = `DONE`** (**11/11 task `done`**, **10/10 nhóm P0**, **12/12 GS PASS**, 0 `CRITICAL`/`HIGH`/`MEDIUM` chặn P0). `OP-03` & `OP-04` đã chốt chính thức theo ủy quyền PO ngày 27/12/2026 (bên dưới). Commit tài liệu tổng kết cuối chỉ cập nhật Docs/Knowns; source SHA đã kiểm thử và chạy Quality #792 là `43ef16ac0e81430a31058a00b500c807d744376c`.

## Chính sách `OP-03` & `OP-04` đã chốt (PO ủy quyền 27/12/2026)

Áp dụng đúng hành vi *fail-closed*, chính xác thập phân và đồng thuận tường minh đã triển khai ở `0358..0366`, được `M07 Independent Reviewer` **`ACCEPT`** và **[Quality #792](https://github.com/MinhQuun/OurSpace/actions/runs/52050660507) PASS** trên `43ef16ac`:

- **`OP-03` (RESOLVED — khóa chặt sau 30 ngày / `closed` / `deleted`):** Trong cửa sổ 30 ngày `Frozen`/`Disconnecting`, chỉ cho phép đối soát các nghĩa vụ đã `Confirmed` trước Frozen theo allowlist `DEC-03`, kiểm ACL sống và ghi audit (`0360`, `0363`). Khi hết 30 ngày (`closed`) hoặc tài khoản `deleted`, chặn toàn bộ thao tác đối soát chung và xuất phạm vi `shared` (*fail-closed*); mỗi tài khoản chỉ còn quyền đọc/xuất dữ liệu `personal` thuộc sở hữu riêng.
- **`OP-04` (RESOLVED — minor units chính xác, chọn tường minh phần dư, FX thủ công nghiêm ngặt):** Thang minor units cố định theo tiền tệ (`0` cho `VND`/`JPY`/`KRW`, `2` cho `USD`/`EUR`/khác; PostgreSQL `numeric` + TypeScript `BigInt`, không dùng floating point). Khi chia không hết (vd `101.001 VND / 2`), **không tự gán phần dư** — hiển thị xem trước và bắt buộc chọn tường minh `remainderAssignee` (`50.501 + 50.500 = 101.001`). Chuyển đổi FX chỉ dùng snapshot thủ công đã xác nhận (`rate`, `effectiveDate`, `sourceLabel`); thiếu FX hoặc phát sinh phần dư lẻ minor unit thì không tự làm tròn (`fxIncomplete=true`, `convertedTotal=null`, trả chi tiết `conversions` & `residues`). Đối soát khác tiền tệ bắt buộc đồng thuận hai bên với `fxRemainder=0` và khớp tuyệt đối `amount * fxRate = receivedAmount + fxFee`.

## 10.11 · Kiểm quyền sau khi đóng cặp hoặc xóa tài khoản · 27/12/2026

- Trên source `43ef16ac`, HEAD tài liệu `afd8b3db`, đối chiếu [Quality #792](https://github.com/MinhQuun/OurSpace/actions/runs/52050660507) attempt 1. PostgreSQL 217/217 (1.288,226 s), gồm 32 bài M07 và 12/12 GS. M06 và M07 Playwright 68/68 (3,4 phút). Đối chiếu lại local trên DB mới `ourspace_m07_1010verify` (367 migration), build 15,002 s, M07 và hồi quy M03–06 desktop/mobile 48/48 (2,2 phút).
- Kiểm tra riêng AC-M07-42 bằng Playwright. Locator ban đầu không tìm thấy nhãn lồng trong select. Dùng vai trò combobox, 2/2 đạt (8,3 s). Cùng khoản 600.000 qua Trip, Activity và Booking, hoàn 100.000, còn 500.000. Tách đúng chuyến khác 400.000, tải lại vẫn đúng, B không thấy dữ liệu riêng.
- Phát hiện REV-0083 sau Quality #792. Mở lại OS-38GJQH, OS-ZTMY8Q và OS-QGNCJR để kiểm tra OP-03 tại DB, API và giao diện. Chính sách đã được ghi nhận tại `afd8b3db`.
- Migration `0367_budget_savings_live_pair_acl.sql` giữ kiểm tra quyền M10 cho các module khác, kiểm tra bổ sung cho M07 theo trạng thái cặp và hai thành viên, thời điểm xác nhận, cổng xuất và việc gửi lại lệnh. Tab báo cáo không tự chuyển từ phạm vi chung đã mất quyền sang phạm vi riêng. Thêm `trip-report.spec.ts` cho AC-M07-42. Typecheck lần đầu báo sai kiểu thông điệp xác nhận trong bài mới, đã khai báo `op: string`. Build sau sửa đạt 13,344 s.
- `python -X utf8 scripts/integration_db.py -k test_m07_op03 -k test_m07_outstanding -k test_m07_gs03 -k test_m07_fx_agreement -k test_m07_shared_budget -k test_m07_export` đạt 8/8 (146,443 s). `-k test_m07_draft_submit -k test_m07_expense_validation -k test_m07_edit_approval_party` đạt 3/3 (40,665 s). `npx playwright test --config playwright.media.config.ts e2e/budget-savings/trip-report.spec.ts e2e/budget-savings/reports-recovery.spec.ts --project=desktop --project=mobile --reporter=list` đạt 8/8 (25,2 s). Bản có sửa draft chạy 2 lần trên DB mới `ourspace_m07_1011d` (368 mục) và bản sao 0366 giữ 34/34 ID Expense (3,938 s).
- Kiểm tra lại trên phạm vi Stage 10.11 tách biệt với Stage 11: `npx eslint src/modules/budget-savings/ e2e/budget-savings/ --max-warnings 0` PASS, `npm test` **400/400** (68 tệp), `npm run test:requirements` **18/18** (0,862 s), `py_compile` PASS.
- `M07 Independent Reviewer` kết luận Stage 10.11 **`ACCEPT`** (`REV-0083`, `M07-NEW-03`, `M07-NEW-04` đều **`VERIFIED_FIXED`**, `AC-M07-42` đạt, 0 `CRITICAL`/`HIGH`/`MEDIUM`, 1 lưu ý `LOW` không chặn).
- Commit source `6beba65c0dd5401a13eb6dc3b380fff042684016` · **PUSHED** (`17` file thuần Stage 10.11, `0` file Stage 11).
- **[Quality #793](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207)**: **PASS cả 3 job** trên exact `master` SHA `6beba65c0dd5401a13eb6dc3b380fff042684016` (tổng **28m 28s**):
  - [postgres](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207/job/160985549251): **PASS** (`28m 18s`).
  - [application](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207/job/160985549066): **PASS** (`25m 51s`; Vitest **68/68 tệp, 400/400 test**, `database` **8/8**, `auth` **17/17**, đầy đủ E2E desktop/mobile M01–M08).
  - [verify](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207/job/160994634132): **PASS** (`3s`).
- **Stage 10 / M07 = `DONE`** (**11/11 task `done`**, **10/10 nhóm P0**, **12/12 GS PASS**, 0 finding chặn). Commit tài liệu cuối chỉ cập nhật Docs/Knowns; SHA đã chạy CI là `6beba65c0dd5401a13eb6dc3b380fff042684016`.

### Đối chiếu nghiệm thu 10.11 trên source `6beba65c`

[Quality #793, lần 1](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207/attempts/1) chạy trên `6beba65c0dd5401a13eb6dc3b380fff042684016`. `6514de75aa0a1fea4f6a3fe54f50711945b1c57d` chỉ thay đổi tài liệu và Knowns. Không chạy lại CI cho phần tổng kết. Các thay đổi M08 ngoài phạm vi trong workspace không thuộc SHA nghiệm thu.

| Phạm vi | Bằng chứng đối chiếu | Kết quả |
|---|---|---|
| [PostgreSQL](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207/job/160985549251) | `npm run test:db`, gồm 24 bài nghiệp vụ M07 và 12 bài `test_m07_recovery_gs01..12` | 221/221 trong 1.650,050 s, 0 lỗi, 0 bỏ qua |
| [Ứng dụng](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207/job/160985549066) | Lint, typecheck, build, unit, requirements | Đạt, unit 400/400, requirements 18/18 trong 0,637 s |
| M06 và M07 | Playwright với hai tài khoản trên desktop và mobile, gồm S04, S08, REV-0083, AC-M07-42 | 72/72 trong 5,7 phút, mỗi thiết bị 22 bài M06 và 14 bài M07 |
| Hồi quy desktop và mobile | Food and Places, Travel and Trip Planner, Couple Calendar và Secret Surprise | 36/36 trong 1,1 phút, 24/24 trong 1,1 phút và 44/44 trong 2,8 phút |
| [Xác nhận](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207/job/160994634132) | Job verify kiểm tra cả hai job bắt buộc | Đạt trong 3 s |

**Kiểm tra bổ sung ngoài CI** · Trên một DB synthetic riêng, áp dụng đúng 368 migration từ `git archive 6beba65c db/migrations` hai lần và xác minh với vai trò runtime thử nghiệm. A tạo hai khoản cùng danh mục, chia sẻ một khoản và không gian tiền với B. Sau khi B bị xóa, A đổi danh mục được cho khoản riêng, khoản chung vẫn giữ danh mục cũ. ID không gian không còn trong chi tiết quỹ. Tạo quỹ, khoản chi, ngân sách hoặc sửa ngân sách bằng ID không gian đã ẩn đều bị từ chối. Đạt 1/1 trong 13,571 s. Đây là lần đối chiếu riêng, không cộng vào 221 bài CI.

Lượt Playwright local với `playwright.media.config.ts` trên `ourspace_m07_1011d` đạt 52/52 (26 desktop và 26 mobile, 3,2 phút). Một lượt unit local chạy đồng thời đã quá thời gian ở hai bài M02 về lưu trữ và HEIC (398/400). Bộ đầy đủ sau đó đạt 400/400 ở local theo nhật ký 10.11 và trên CI đúng SHA. Không thay đổi ngưỡng hoặc loại bỏ bài kiểm tra.
