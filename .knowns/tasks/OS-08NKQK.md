---
id: OS-08NKQK
title: Stage10.02 — M07 Expense Ledger, payers và nguồn M03/M04
status: in-review
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:50:59.221Z'
updatedAt: '2026-12-27T02:09:36.531Z'
timeSpent: 0
---
# Stage10.02 — M07 Expense Ledger, payers và nguồn M03/M04

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-02 · AC-M07-01–14,83,85 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Payment khớp tuyệt đối, nhiều payer, nguồn không trùng, receipt ACL, trạng thái và retry.
- [ ] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
10.02 PASS local: 0359 (360 mig, fresh 2x 6.57s, upg 2x 1.87s), lint/typecheck/unit 397/req 18/build 138, PG M07 + M02/M03/M04, E2E desktop/mobile 8/8. Chờ review & CI.

10.06 · Migration 0363, budget_savings.py và financial-guards.spec.ts. Lưu snapshot trước sửa. Kiểm tra người tham gia cùng cặp, payer và các khoản cần duyệt. Đã thử sửa nháp, từ chối dữ liệu thiếu, chống trùng, ACL M02 với hai tài khoản. REV-0082 chờ sửa tổng ròng liên module. Chờ review độc lập và CI đúng SHA.

10.07 · REV-0082, 0364. test_m07_net_m03_visit_and_m04_multi_source_after_refund và test_m07_trip_visit_indirect_usage_and_precision cùng 4 hồi quy M03/M04 đạt 6/6 trong 75,183 s. Visit, Trip, Activity và Booking dùng 1 Expense 600000 → 500000 → 520000, private ẩn với B, xóa nguồn giữ sổ. Nâng cấp 0363 giữ 26 ID. Chờ review.
<!-- SECTION:NOTES:END -->

