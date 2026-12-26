# Stage 10 · Kiểm kê P0 Budget & Savings

Nguồn [BRD M07](../01_OURSPACE_MASTER_SPEC_APPROVED.md) §2, 6, 10–16 và [mục tiêu](../00_OURSPACE_CODEX_GOAL_RUN_ALL.md) §E–G. Mỗi dòng tra theo mã P0 ở bảng đầu để xác định task, điểm triển khai, API, UI và kiểm thử. Dấu — là chưa có bằng chứng. Mỗi GS còn cần reload và phục hồi.

P1 ngoài nghiệm thu gồm provider FX, rollover, PDF, import, báo cáo nhiều kỳ, ownership và cảnh báo ngoài ứng dụng. P2 gồm ngân hàng, chuyển tiền, OCR và dự báo.

| P0 | Knowns | Phạm vi | Migration / implementation | API / UI | Kiểm thử | Kết quả |
|---|---|---|---|---|---|---|
| P0-M07-01 | OS-38GJQH | Money Spaces, ACL và revoke | 0358 (spaces ACL, revoke); còn Expense/Receipt/OP-03 | `space.*`, `workspace.tsx` | `test_m07_money_spaces_acl_does_not_leak_private_funds`, `savings.spec.ts` | Đang làm (10.01) |
| P0-M07-02 | OS-08NKQK | Expense Ledger, payers và nguồn M03/M04 | 0336, 0344–45, 0359 (`categories`, `expenses` mở rộng, M02 receipt) | `expense.*`, `expenses-panel.tsx` | `budget_savings.py`, `expenses-splits.spec.ts`, M02/M03/M04 hồi quy | Đạt local 10.02 (chờ review & CI) |
| P0-M07-03 | OS-31WKBD | Split và approval từng phiên bản | 0359 (`compute_split`, `expense_approvals`) | `split.ts`, `expenses-panel.tsx` | `split.test.ts` 4/4, `budget_savings.py`, `expenses-splits.spec.ts` | Đạt local 10.02 (OP-04 fail-closed) |
| P0-M07-04 | OS-RKVTQ4 | Settlement từng phần và net balance | 0360 (`settlements`, `compute_balances`, DEC-03/OP-03) | `settlement.*`, `settlements-panel.tsx` | `budget_savings.py`, `settlements-refunds.spec.ts` | Đạt local 10.03 (OP-03 fail-closed sau 30d) |
| P0-M07-05 | OS-DZWA3B | Refund, adjustment và void | 0360 (`expense_refunds`, `expense_adjustments`, `obligation_approvals`, void guard) | `refund.*`, `adjustment.*`, `expense.void`, `settlements-panel.tsx` | `budget_savings.py`, `settlements-refunds.spec.ts` | Đạt local 10.03 (chờ review & CI) |
| P0-M07-06 | OS-PMFGKG | Budget và cảnh báo | 0361 · budget_usage, change_planning | budget.create/edit/close · planning-panel.tsx | test_m07_gs08_gs09_budgets_recurring_and_fx, test_m07_planning_limits_acl_calendar_and_fx_precision, budgets-recurring-fx.spec.ts | 10.04 local, chờ review |
| P0-M07-07 | OS-83TC50 | Savings Goal, confirmed movements và M06 | 0358 (`funds`, `movements`, `fund_links`, `history`) | `/api/budget-savings`, `/budget-savings`, `LinkedProgress` | `budget_savings.py` 4/4, `savings.spec.ts` 6/6 (desktop/mobile) | Đạt local 10.01 (chờ review & CI) |
| P0-M07-08 | OS-TZXJPF | Recurring candidates | 0361 · next_due_date, recurring_rules, recurring_candidates | recurring.* · planning-panel.tsx | test_m07_planning_limits_acl_calendar_and_fx_precision, test_m07_gs08_gs09_budgets_recurring_and_fx, budgets-recurring-fx.spec.ts | 10.04 local, chờ review |
| P0-M07-09 | OS-2K2ND7 | Currency và FX snapshots | 0361 · multi_currency_summary, check_fx_confirmation | fx.save, settlement.create_cross_currency · planning-panel.tsx, settlements-panel.tsx | test_m07_fx_agreement_and_partial_outstanding, budgets-recurring-fx.spec.ts | 10.04 local, OP-04 còn mở |
| P0-M07-10 | OS-ZTMY8Q | Reports, export, audit và recovery | — | — | — | Chưa đạt |

Review và Quality · OS-QGNCJR. M06 · OS-6B1VD9. OP-03 chỉ chặn quyền và hậu kỳ sau Closed/Delete (AC23–27,73,80–81). OP-04 chặn chính sách minor units/phần dư và FX chưa duyệt (AC15,17–19,62,64–65).

## D

| Mã | Yêu cầu | P0 | Kết quả |
|---|---|---|---|
| D01 | Không gian tài chính | 01 | Chưa xác minh |
| D02 | Quyền mặc định | 01 | Chưa xác minh |
| D03 | Nhập giao dịch | 02 | Chưa xác minh |
| D04 | Expense | 02 | Chưa xác minh |
| D05 | Nhiều Payer | 02 | Chưa xác minh |
| D06 | Split Methods | 03 | Chưa xác minh |
| D07 | Split mặc định | 03 | Chưa xác minh |
| D08 | Duyệt nghĩa vụ | 03 | Chưa xác minh |
| D09 | Expense Status | 02 | Chưa xác minh |
| D10 | Shared Balances | 04 | Chưa xác minh |
| D11 | Settlement | 04 | Chưa xác minh |
| D12 | Settlement đã xác nhận | 04 | Chưa xác minh |
| D13 | Refund | 05 | Chưa xác minh |
| D14 | Budgets | 06 | 10.04 · Có kiểm thử local, chờ review |
| D15 | Budget Alerts | 06 | 10.04 · Có kiểm thử local, chờ review |
| D16 | Kỳ Budget | 06 | 10.04 · Có kiểm thử local, chờ review |
| D17 | Vượt ngân sách | 06 | 10.04 · Có kiểm thử local, chờ review |
| D18 | Savings | 07 | Chưa xác minh |
| D19 | Savings Transactions | 07 | Chưa xác minh |
| D20 | Target Reached | 07 | Chưa xác minh |
| D21 | Contribution vs Ownership | 07 | Chưa xác minh |
| D22 | Bản chất số dư | 07 | Chưa xác minh |
| D23 | Recurring Expense | 08 | 10.04 · Có kiểm thử local, chờ review |
| D24 | Đa tiền tệ | 09 | 10.04 · Có kiểm thử local, chờ review |
| D25 | Exchange Rate | 09 | 10.04 · Có kiểm thử local, chờ review |
| D26 | Cross-module | 02 | Chưa xác minh |
| D27 | Bảo mật tài chính | 01 | Chưa xác minh |
| D28 | Reports/Export | 10 | Chưa xác minh |
| D29 | Audit/Recovery | 10 | Chưa xác minh |
| D30 | Collaboration/Devices | 01 | Chưa xác minh |

## FN

| Mã | Yêu cầu | P0 | Kết quả |
|---|---|---|---|
| FN-01 | Our Money Home | 01 | Chưa xác minh |
| FN-02 | Expense Ledger | 02 | Chưa xác minh |
| FN-03 | Add / Edit Expense | 02 | Chưa xác minh |
| FN-04 | Expense Detail | 02 | Chưa xác minh |
| FN-05 | Split Expense | 03 | Chưa xác minh |
| FN-06 | Shared Balances | 04 | Chưa xác minh |
| FN-07 | Settlements | 04 | Chưa xác minh |
| FN-08 | Money Spaces | 01 | Chưa xác minh |
| FN-09 | Budgets Overview | 06 | 10.04 · Có kiểm thử local, chờ review |
| FN-10 | Budget Detail | 06 | 10.04 · Có kiểm thử local, chờ review |
| FN-11 | Savings Dashboard | 07 | Chưa xác minh |
| FN-12 | Create / Edit Savings Goal | 07 | Chưa xác minh |
| FN-13 | Savings Goal Detail | 07 | Chưa xác minh |
| FN-14 | Contributions & Withdrawals | 07 | Chưa xác minh |
| FN-15 | Recurring Expenses | 08 | 10.04 · Có kiểm thử local, chờ review |
| FN-16 | Categories & Rules | 02 | Chưa xác minh |
| FN-17 | Search & Filters | 10 | Chưa xác minh |
| FN-18 | Reports & Insights | 10 | Chưa xác minh |
| FN-19 | Linked Expenses | 02 | Chưa xác minh |
| FN-20 | Permissions, Audit, Trash & Export | 10 | Chưa xác minh |

## UC

| Mã | Yêu cầu | P0 | Kết quả |
|---|---|---|---|
| UC-M07-01 | Create Private Expense | 02 | Chưa xác minh |
| UC-M07-02 | Create Shared Expense | 02 | Chưa xác minh |
| UC-M07-03 | Split Expense Equally | 03 | Chưa xác minh |
| UC-M07-04 | Split Expense Unequally | 03 | Chưa xác minh |
| UC-M07-05 | Multiple Payers | 02 | Chưa xác minh |
| UC-M07-06 | Approve or Reject Allocation | 03 | Chưa xác minh |
| UC-M07-07 | View Shared Balance | 04 | Chưa xác minh |
| UC-M07-08 | Record Partial Settlement | 04 | Chưa xác minh |
| UC-M07-09 | Confirm Settlement | 04 | Chưa xác minh |
| UC-M07-10 | Record Partial Refund | 05 | Chưa xác minh |
| UC-M07-11 | Adjust Confirmed Expense | 05 | Chưa xác minh |
| UC-M07-12 | Create Monthly Budget | 06 | 10.04 · Có kiểm thử local, chờ review |
| UC-M07-13 | Create Trip Budget | 06 | 10.04 · Có kiểm thử local, chờ review |
| UC-M07-14 | Create Savings Goal | 07 | Chưa xác minh |
| UC-M07-15 | Contribute to Savings | 07 | Chưa xác minh |
| UC-M07-16 | Withdraw from Savings | 07 | Chưa xác minh |
| UC-M07-17 | Link Savings Goal to M06 | 07 | Chưa xác minh |
| UC-M07-18 | Create Recurring Expense | 08 | 10.04 · Có kiểm thử local, chờ review |
| UC-M07-19 | Record Multi-currency Expense | 09 | 10.04 · Có kiểm thử local, chờ review |
| UC-M07-20 | Link Expense to Visit/Trip | 02 | Chưa xác minh |
| UC-M07-21 | Export & Restore Financial Data | 10 | Chưa xác minh |
| UC-M07-22 | Concurrent Financial Edits | 03 | Chưa xác minh |

## GS

| Mã | Yêu cầu | P0 | Kết quả |
|---|---|---|---|
| GS-01 | Equal split | 03 | Đạt local 10.02 (PG + E2E desktop/mobile) |
| GS-02 | Multiple payer | 02 | Đã thử một phần · cần kiểm tra lại đúng số liệu BRD, reload và phục hồi |
| GS-03 | Offset two directions | 04 | Đạt local 10.03 (PG giữ cả 2 dòng, net 200k) |
| GS-04 | Partial settle | 04 | Đã thử một phần · cần kiểm tra lại đúng số liệu BRD, reload và phục hồi |
| GS-05 | Refund after settle | 05 | Đạt local 10.03 (PG net 500k, A→B 50k, giữ settlement cũ) |
| GS-06 | Save + spend | 07 | Đạt local 10.01 (PG `test_m07_gs06_withdrawal_linked_to_expense_no_double_spend`; chờ reload/recovery 10.05) |
| GS-07 | Rounding | 03 | Đạt local 10.02 (101001 VND -> 50501+50500, OP-04 chọn tường minh) |
| GS-08 | FX absent | 09 | 10.04 · PostgreSQL, chờ phục hồi |
| GS-09 | Multi-budget | 06 | 10.04 · PostgreSQL, chờ phục hồi |
| GS-10 | Retry | 10 | Chưa xác minh |
| GS-11 | Privacy | 01 | Đã thử một phần · cần kiểm tra lại đúng số liệu BRD, reload và phục hồi |
| GS-12 | Unconfirmed split | 03 | Đã thử một phần · cần kiểm tra lại đúng số liệu BRD, reload và phục hồi |

## EX

| Mã | Yêu cầu | P0 | Kết quả |
|---|---|---|---|
| EX-M07-01 | Expense thiếu tên | 02 | Chưa xác minh |
| EX-M07-02 | Expense amount 0 hoặc âm | 02 | Chưa xác minh |
| EX-M07-03 | Thiếu Currency | 09 | Chưa xác minh |
| EX-M07-04 | Không rõ người đã trả | 02 | Chưa xác minh |
| EX-M07-05 | Tổng Payment khác tổng hóa đơn | 02 | Chưa xác minh |
| EX-M07-06 | Tổng Allocation khác tổng | 03 | Chưa xác minh |
| EX-M07-07 | Equal Split tạo phần dư | 03 | Chưa xác minh |
| EX-M07-08 | Partner chưa duyệt | 03 | Chưa xác minh |
| EX-M07-09 | Partner từ chối | 03 | Chưa xác minh |
| EX-M07-10 | Expense đang Pending | 03 | Chưa xác minh |
| EX-M07-11 | Sửa amount sau khi split | 03 | Chưa xác minh |
| EX-M07-12 | Đổi Payer sau Settlement | 05 | Chưa xác minh |
| EX-M07-13 | Một Expense có hai Payer | 02 | Chưa xác minh |
| EX-M07-14 | Một người chịu 100%, người khác trả | 03 | Chưa xác minh |
| EX-M07-15 | Gửi lại request tạo Expense | 02 | Chưa xác minh |
| EX-M07-16 | Hai Expense có vẻ trùng | 02 | Chưa xác minh |
| EX-M07-17 | Settlement Pending | 04 | Chưa xác minh |
| EX-M07-18 | Settlement trả một phần | 04 | Chưa xác minh |
| EX-M07-19 | Settlement vượt số nợ | 04 | Chưa xác minh |
| EX-M07-20 | Settlement confirm nhầm | 04 | Chưa xác minh |
| EX-M07-21 | Một chuyển khoản được ghi hai Settlement | 04 | Chưa xác minh |
| EX-M07-22 | Refund vượt amount có thể hoàn | 05 | Chưa xác minh |
| EX-M07-23 | Refund sau khi đã settle | 05 | Chưa xác minh |
| EX-M07-24 | Phí hủy đã nằm trong số không hoàn | 05 | Chưa xác minh |
| EX-M07-25 | Expense thuộc nhiều Budget | 06 | 10.04 · Có kiểm thử local, chờ review |
| EX-M07-26 | Budget vượt giới hạn | 06 | 10.04 · Có kiểm thử local, chờ review |
| EX-M07-27 | Expense cuối tháng | 06 | 10.04 · Có kiểm thử local, chờ review |
| EX-M07-28 | Điều chỉnh Budget kỳ đã chốt | 06 | 10.04 · Có kiểm thử local, chờ review |
| EX-M07-29 | Trip nguồn bị xóa | 02 | Chưa xác minh |
| EX-M07-30 | Visit nguồn bị xóa | 02 | Chưa xác minh |
| EX-M07-31 | Savings target 0 hoặc âm | 07 | Chưa xác minh |
| EX-M07-32 | Contribution Pending | 07 | Chưa xác minh |
| EX-M07-33 | Contribution retry/trùng | 07 | Chưa xác minh |
| EX-M07-34 | Withdrawal vượt available balance | 07 | Chưa xác minh |
| EX-M07-35 | Withdrawal để mua vé | 07 | Chưa xác minh |
| EX-M07-36 | Quỹ đạt target | 07 | Chưa xác minh |
| EX-M07-37 | Đổi target sau nhiều Contribution | 07 | Chưa xác minh |
| EX-M07-38 | Xóa Savings Goal có movement | 07 | Chưa xác minh |
| EX-M07-39 | Recurring candidate chưa thực trả | 08 | 10.04 · Có kiểm thử local, chờ review |
| EX-M07-40 | Recurring được xử lý nhiều lần | 08 | 10.04 · Có kiểm thử local, chờ review |
| EX-M07-41 | Expense ngoại tệ thiếu FX | 09 | 10.04 · Có kiểm thử local, chờ review |
| EX-M07-42 | Tỷ giá thay đổi | 09 | Chưa xác minh |
| EX-M07-43 | Settlement bằng currency khác | 09 | 10.04 · Có kiểm thử local, chờ review |
| EX-M07-44 | Shared Expense có Private Receipt | 01 | Chưa xác minh |
| EX-M07-45 | Search/Reports có dữ liệu Private | 01 | Chưa xác minh |
| EX-M07-46 | Thu hồi quyền khi tab còn mở | 01 | Chưa xác minh |
| EX-M07-47 | A/B cùng sửa Split | 03 | Chưa xác minh |
| EX-M07-48 | Mất mạng khi đang Save | 02 | Chưa xác minh |
| EX-M07-49 | Restore Expense/Settlement cùng quan hệ | 10 | Chưa xác minh |
| EX-M07-50 | Export nhiều rights/currencies | 10 | Chưa xác minh |

## BR

| Mã | Yêu cầu | P0 | Kết quả |
|---|---|---|---|
| BR-M07-01 | Private mặc định cho Expense, Budget, Savings Goal và đối tượng tài chính mới. | 01 | Chưa xác minh |
| BR-M07-02 | Shared Expense cần lộ đủ phần cần thiết để bên được phân bổ kiểm và xác nhận. | 01 | Chưa xác minh |
| BR-M07-03 | Chia sẻ Expense không tự chia sẻ Expense khác cùng category/space. | 01 | Chưa xác minh |
| BR-M07-04 | Quyền Expense, Budget, Savings Goal, chứng từ/file được kiểm tra theo từng tài nguyên. | 01 | Chưa xác minh |
| BR-M07-05 | Không được suy ra/tiết lộ tiền Private thông qua tổng hợp hoặc báo cáo. | 01 | Chưa xác minh |
| BR-M07-06 | Không suy ra số dư ngân hàng thật từ các giao dịch khai báo. | 01 | Chưa xác minh |
| BR-M07-07 | Tổng Expense Payment phải bằng tổng Expense đã ghi nhận là được trả. | 02 | Chưa xác minh |
| BR-M07-08 | Tổng Expense Allocation phải bằng Expense tương ứng trong currency gốc. | 03 | Chưa xác minh |
| BR-M07-09 | Payer không bắt buộc là người chịu phần chi cuối. | 02 | Chưa xác minh |
| BR-M07-10 | Một Expense có thể link nhiều đối tượng nhưng chỉ count một lần ở tổng phù hợp. | 02 | Chưa xác minh |
| BR-M07-11 | Sửa Expense confirmed phải bảo vệ history và settlement liên quan. | 02 | Chưa xác minh |
| BR-M07-12 | Bên bị ảnh hưởng phải chấp thuận nghĩa vụ Shared trước khi là confirmed debt. | 03 | Chưa xác minh |
| BR-M07-13 | Expense Rejected không tự tạo nghĩa vụ chính thức. | 03 | Chưa xác minh |
| BR-M07-14 | Expense bình thường không dùng amount âm để mô tả Refund. | 02 | Chưa xác minh |
| BR-M07-15 | Void/Delete Expense không cascade Visit/Trip/Event/tài sản liên kết. | 02 | Chưa xác minh |
| BR-M07-16 | Tổng Split Allocation bằng tổng chi trong currency gốc. | 03 | Chưa xác minh |
| BR-M07-17 | Rounding residue phải được phân bổ minh bạch và xác định. | 03 | Chưa xác minh |
| BR-M07-18 | Sửa Split phải giữ lịch sử Payment và approval liên quan. | 03 | Chưa xác minh |
| BR-M07-19 | Không tăng nợ confirmed nếu bên chịu khoản chia chưa approve. | 03 | Chưa xác minh |
| BR-M07-20 | Phân biệt Amount paid và Amount owed trong UI và report. | 03 | Chưa xác minh |
| BR-M07-21 | Settlement không phải Expense mới và không cộng tổng chi. | 04 | Chưa xác minh |
| BR-M07-22 | Settlement chưa được receiver confirmed không tự giảm nghĩa vụ. | 04 | Chưa xác minh |
| BR-M07-23 | Cho phép Settlement từng phần. | 04 | Chưa xác minh |
| BR-M07-24 | Idempotency: không trừ debt hai lần cho một Settlement. | 04 | Chưa xác minh |
| BR-M07-25 | Settlement confirmed cần quy trình correction/reversal có audit. | 04 | Chưa xác minh |
| BR-M07-26 | Net Balance không thay thế đối soát theo từng giao dịch. | 04 | Chưa xác minh |
| BR-M07-27 | Không net trực tiếp khác currency nếu chưa có conversion/approval. | 09 | Chưa xác minh |
| BR-M07-28 | Refund phải link Expense gốc. | 05 | Chưa xác minh |
| BR-M07-29 | Tổng Refund không vượt giá trị có thể hoàn nếu không có điều chỉnh đặc biệt hợp lệ. | 05 | Chưa xác minh |
| BR-M07-30 | Refund không xóa Expense hoặc settlement lịch sử. | 05 | Chưa xác minh |
| BR-M07-31 | Partial Refund phải xác định allocation tới affected persons. | 05 | Chưa xác minh |
| BR-M07-32 | Chi phí ròng lấy từ Expense, Refund và Adjustment hợp lệ, tránh double count. | 05 | Chưa xác minh |
| BR-M07-33 | Budget là hạn mức/dự toán chứ không là tài khoản tiền thực. | 06 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-34 | Expense có thể thuộc nhiều Budget nhưng khi tổng hợp không nhân đôi. | 06 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-35 | Estimate không tự thành Expense đã thanh toán. | 06 | Chưa xác minh |
| BR-M07-36 | Budget vượt ngưỡng chỉ cảnh báo, không tự chặn Expense hợp lệ. | 06 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-37 | Kỳ Budget có start/end/timezone/ranh giới ngày rõ. | 06 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-38 | Sửa Budget không sửa Expense gốc hoặc settlement. | 06 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-39 | Không đưa Expense Private vào số liệu Budget Shared để lộ quyền. | 06 | Chưa xác minh |
| BR-M07-40 | Chốt kỳ Budget phải giữ lịch sử số và correction. | 06 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-41 | Savings Goal có thể có hoặc không có deadline. | 07 | Chưa xác minh |
| BR-M07-42 | Target Amount có currency và giá trị hợp lệ. | 07 | Chưa xác minh |
| BR-M07-43 | Savings balance tính từ starting, contributions, withdrawals, adjustments confirmed. | 07 | Chưa xác minh |
| BR-M07-44 | Pending Contribution không được coi là saldo confirmed. | 07 | Chưa xác minh |
| BR-M07-45 | Withdrawal tuân thủ quyền và approval, đặc biệt quỹ Shared. | 07 | Chưa xác minh |
| BR-M07-46 | Contribution và Withdrawal không tự thành Expense. | 07 | Chưa xác minh |
| BR-M07-47 | Savings Goal link M06/M04 không tạo số dư thứ hai. | 07 | Chưa xác minh |
| BR-M07-48 | Target reached không tự Completed/quỹ đóng. | 07 | Chưa xác minh |
| BR-M07-49 | Đổi target cần lưu vết target cũ. | 07 | Chưa xác minh |
| BR-M07-50 | Contribution history không tự biểu thị quyền sở hữu tài sản. | 07 | Chưa xác minh |
| BR-M07-51 | Withdrawal không vượt số dư có thể rút trừ khi có adjustment policy đặc biệt. | 07 | Chưa xác minh |
| BR-M07-52 | Số dư tiết kiệm không được giới thiệu là bank-verified. | 07 | Chưa xác minh |
| BR-M07-53 | Recurring Rule không tự xác nhận Expense đã trả. | 08 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-54 | Mỗi occurrence có id ổn định, không sinh trùng khi retry. | 08 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-55 | Sửa template không sửa Expense confirmed quá khứ. | 08 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-56 | Pause/End recurring rule ngăn tạo future occurrences không hợp lệ. | 08 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-57 | Mỗi Amount chính thức có Currency. | 09 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-58 | Không cộng trực tiếp Amount khác currency. | 09 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-59 | FX rate snapshot ghi phương pháp/nguồn và ngày. | 09 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-60 | Original amount/currency không biến mất sau conversion. | 09 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-61 | Missing FX làm báo cáo chưa đủ dữ liệu, không âm thầm loại khoản chi. | 09 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-62 | Settlement khác currency phải có conversion đồng thuận hai bên. | 09 | 10.04 · Có kiểm thử local, chờ review |
| BR-M07-63 | M07 sở hữu Expense/Split/Settlement/Budget/Savings làm nguồn tiền chính thức. | 02 | Chưa xác minh |
| BR-M07-64 | M03/M04/M06 không tạo sổ chi hoặc balance độc lập. | 02 | Chưa xác minh |
| BR-M07-65 | Không nhân đôi Expense dù có nhiều cross-module links. | 02 | Chưa xác minh |
| BR-M07-66 | Xóa đối tượng nguồn không tự xóa Expense confirmed. | 02 | Chưa xác minh |
| BR-M07-67 | Shared linked item không tự cho xem tài chính Private. | 01 | Chưa xác minh |
| BR-M07-68 | Cross-module creation có identity/chống retry duplicate. | 02 | Chưa xác minh |
| BR-M07-69 | Dữ liệu confirmed có audit trail đủ để trace. | 10 | Chưa xác minh |
| BR-M07-70 | Không đơn phương xóa dấu vết debt hoặc Settlement đã confirmed. | 10 | Chưa xác minh |
| BR-M07-71 | Revocation ngăn truy cập mới kể cả form đang mở. | 01 | Chưa xác minh |
| BR-M07-72 | Trash và Export kiểm quyền đầy đủ. | 10 | Chưa xác minh |
| BR-M07-73 | Restore không duplicate Expense/Settlement/Contribution. | 10 | Chưa xác minh |
| BR-M07-74 | Report phân biệt confirmed/pending/estimate/missing FX. | 10 | Chưa xác minh |
| BR-M07-75 | Lưu/approve/settle phải phản hồi đúng trạng thái, không false success. | 10 | Chưa xác minh |
| BR-M07-76 | Cập nhật ảnh hưởng nghĩa vụ người kia phải xử lý conflict và approval cũ. | 03 | Chưa xác minh |

## AC

| Mã | Yêu cầu | P0 | Kết quả |
|---|---|---|---|
| AC-M07-01 | Create Private Expense | 02 | Chưa xác minh |
| AC-M07-02 | Expense thiếu tên | 02 | Chưa xác minh |
| AC-M07-03 | Expense amount 0/âm | 02 | Chưa xác minh |
| AC-M07-04 | Original Currency | 02 | Chưa xác minh |
| AC-M07-05 | Một Payer | 02 | Chưa xác minh |
| AC-M07-06 | Hai Payer | 02 | Chưa xác minh |
| AC-M07-07 | Receipt M02 | 01 | Chưa xác minh |
| AC-M07-08 | M03 Visit link | 02 | Chưa xác minh |
| AC-M07-09 | M04 Trip link | 02 | Chưa xác minh |
| AC-M07-10 | Nhiều nguồn link | 02 | Chưa xác minh |
| AC-M07-11 | Shared Expense B chưa approve | 03 | Chưa xác minh |
| AC-M07-12 | B Reject | 03 | Chưa xác minh |
| AC-M07-13 | Edit Confirmed Expense | 05 | Chưa xác minh |
| AC-M07-14 | Void Expense | 05 | Chưa xác minh |
| AC-M07-15 | Equal Split | 03 | POLICY_BLOCKED một phần · OP-04 |
| AC-M07-16 | Fixed Amount | 03 | Chưa xác minh |
| AC-M07-17 | Percentage Split | 03 | POLICY_BLOCKED một phần · OP-04 |
| AC-M07-18 | Weighted Split | 03 | POLICY_BLOCKED một phần · OP-04 |
| AC-M07-19 | Rounding residue | 03 | POLICY_BLOCKED một phần · OP-04 |
| AC-M07-20 | A trả hộ B | 03 | Chưa xác minh |
| AC-M07-21 | A/B cùng trả | 03 | Chưa xác minh |
| AC-M07-22 | Netting ngược chiều | 04 | Chưa xác minh |
| AC-M07-23 | Partial Settlement | 04 | POLICY_BLOCKED một phần · OP-03 |
| AC-M07-24 | Pending Settlement | 04 | POLICY_BLOCKED một phần · OP-03 |
| AC-M07-25 | Receiver confirmation | 04 | POLICY_BLOCKED một phần · OP-03 |
| AC-M07-26 | Settlement idempotency | 04 | POLICY_BLOCKED một phần · OP-03 |
| AC-M07-27 | Correct Confirmed Settlement | 04 | POLICY_BLOCKED một phần · OP-03 |
| AC-M07-28 | Partial Refund | 05 | Chưa xác minh |
| AC-M07-29 | Refund after Settlement | 05 | Chưa xác minh |
| AC-M07-30 | Cancellation fee | 05 | Chưa xác minh |
| AC-M07-31 | Monthly Budget | 06 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-32 | Category Budget | 06 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-33 | Trip Budget | 06 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-34 | One Expense in many Budgets | 06 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-35 | 80% budget alert | 06 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-36 | 100%/>100% alert | 06 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-37 | Expense over Budget | 06 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-38 | Estimate vs Expense | 06 | Chưa xác minh |
| AC-M07-39 | Close Budget period | 06 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-40 | Refund affects Budget | 06 | Chưa xác minh |
| AC-M07-41 | Category Spending report | 10 | Chưa xác minh |
| AC-M07-42 | Trip Spending report | 10 | Chưa xác minh |
| AC-M07-43 | Missing FX report | 09 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-44 | B reporting vs A Private | 01 | Chưa xác minh |
| AC-M07-45 | Create Personal Savings | 07 | Chưa xác minh |
| AC-M07-46 | Create Shared Savings | 07 | Chưa xác minh |
| AC-M07-47 | Invalid Target | 07 | Chưa xác minh |
| AC-M07-48 | Confirmed Contribution | 07 | Chưa xác minh |
| AC-M07-49 | Pending Contribution | 07 | Chưa xác minh |
| AC-M07-50 | Idempotent Contribution | 07 | Chưa xác minh |
| AC-M07-51 | Confirmed Withdrawal | 07 | Chưa xác minh |
| AC-M07-52 | Excess Withdrawal | 07 | Chưa xác minh |
| AC-M07-53 | Withdrawal funds Expense | 07 | Chưa xác minh |
| AC-M07-54 | Savings over target | 07 | Chưa xác minh |
| AC-M07-55 | Target Reached | 07 | Chưa xác minh |
| AC-M07-56 | Change Target | 07 | Chưa xác minh |
| AC-M07-57 | Track A/B contributions | 07 | Chưa xác minh |
| AC-M07-58 | Link M06 Goal | 07 | Chưa xác minh |
| AC-M07-59 | Link M04 Trip | 07 | Chưa xác minh |
| AC-M07-60 | Archive Savings | 07 | Chưa xác minh |
| AC-M07-61 | Expense by JPY | 09 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-62 | JPY→VND conversion | 09 | 10.04 · Có kiểm thử local, chờ review · POLICY_BLOCKED một phần · OP-04 |
| AC-M07-63 | No FX rate | 09 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-64 | Multiple currencies report | 09 | 10.04 · Có kiểm thử local, chờ review · POLICY_BLOCKED một phần · OP-04 |
| AC-M07-65 | Cross-currency settlement | 09 | 10.04 · Có kiểm thử local, chờ review · POLICY_BLOCKED một phần · OP-04 |
| AC-M07-66 | Create Recurring Rule | 08 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-67 | Recurring due candidate | 08 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-68 | Recurring retry | 08 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-69 | Stop recurring | 08 | 10.04 · Có kiểm thử local, chờ review |
| AC-M07-70 | Create Private Money Space | 01 | Chưa xác minh |
| AC-M07-71 | Share one Expense | 01 | Chưa xác minh |
| AC-M07-72 | Private Receipt in Shared Expense | 01 | Chưa xác minh |
| AC-M07-73 | Revoke Access | 01 | POLICY_BLOCKED một phần · OP-03 |
| AC-M07-74 | Concurrent Expense Edit | 03 | Chưa xác minh |
| AC-M07-75 | No forged confirmation | 04 | Chưa xác minh |
| AC-M07-76 | Audit of Money Adjustment | 10 | Chưa xác minh |
| AC-M07-77 | Trash Expense | 10 | Chưa xác minh |
| AC-M07-78 | Cannot erase settled debt | 10 | Chưa xác minh |
| AC-M07-79 | Restore within 30 days | 10 | Chưa xác minh |
| AC-M07-80 | Personal export | 10 | POLICY_BLOCKED một phần · OP-03 |
| AC-M07-81 | Shared export | 10 | POLICY_BLOCKED một phần · OP-03 |
| AC-M07-82 | Backup/restore consistency | 10 | Chưa xác minh |
| AC-M07-83 | Mobile Expense CRUD | 02 | Chưa xác minh |
| AC-M07-84 | Desktop Budget/Savings | 07 | Chưa xác minh |
| AC-M07-85 | Save under network failure | 10 | Chưa xác minh |
