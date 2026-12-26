---
id: OS-6B1VD9
title: Stage09.04 — M06 Hợp đồng đọc Savings M07
status: blocked
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:45.379Z'
updatedAt: '2026-12-26T15:46:34.060Z'
timeSpent: 0
---
# Stage09.04 — M06 Hợp đồng đọc Savings M07

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-06 · AC-M06-45–47. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 S04 đọc target, confirmed balance, currency và trạng thái thật theo ACL
- [ ] #2 Không tạo ledger/balance M06, không lộ transaction hoặc cache khi mất quyền
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu §9.6 và UC-M07-17. Kiểm tra nguồn thật trước S04, không tạo ledger trong M06.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
BLOCKED_BY_DEPENDENCY tại 519250c1. Chưa có Savings Goal, giao dịch contribution, resolver ACL/confirmed balance của M07. AC-M06-45..47, S04 và phần Savings S08 chưa thể xác minh bằng Expense M04.

Kiểm tra lại sau 09.08, e9aae0e4433c3dfc93111376e8ca6f1fdb3a5278 trên DB synthetic ourspace_m06_0908a (358 migration). budget_savings chỉ có expenses, expense_allocations, expense_payments, expense_sources. Không có nguồn Savings Goal hay hàm đọc số dư theo quyền. M06 không có cột balance/ledger. Giữ BLOCKED_BY_DEPENDENCY theo M07 §9.6, UC-M07-17. Để xác minh D18, BG-13, UC-M06-14, AC-M06-45–47 và EX-M06-31–32 cần ref thực, target/currency, số dư đã xác nhận, trạng thái và thời điểm nguồn theo quyền từng người. S04 còn thiếu lần nạp 500.000 và kiểm tra khi rút hoặc mất quyền. S08 còn thiếu giữ nguồn Savings và ref sau Restore. Không đóng AC bằng Expense. Quality #790 attempt 1 PASS cả ba job chỉ cho phạm vi hiện có.
<!-- SECTION:NOTES:END -->

