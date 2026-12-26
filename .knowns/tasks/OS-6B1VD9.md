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
updatedAt: '2026-12-26T08:22:25.272Z'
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
<!-- SECTION:NOTES:END -->

