---
id: OS-VZGE7G
title: Stage08.04 — M04 Trip Budget vs M07 actual Expenses single-count multi-currency
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:46.913Z'
updatedAt: '2026-12-25T23:35:56.336Z'
completedAt: '2026-12-25T23:35:56.336Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-41,AC-M04-42,AC-M04-43,AC-M04-44
---
# Stage08.04 — M04 Trip Budget vs M07 actual Expenses single-count multi-currency

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-05. D15-D16. AC-M04-41..44. TP-13.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Separate Planned Budget categories from M07-owned Expenses; create/link/unlink confirmed personal expenses in budget_savings without duplicating a ledger in M04.
- [x] #2 Count each visible Expense ID once across Trip/Activity/Booking/Visit links, hide private expenses from totals, and keep currencies separate when no approved FX exists.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
08.04a · D14–16, AC35–44. Checklist theo item có phiên bản và copy reset. M07 personal expense, lọc ACL từng nguồn, unique ID và currency. Kiểm tra PostgreSQL và A/B desktop/mobile.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0344 + TP-13. budget_savings.trip_expense, trip_budget. PASS PostgreSQL khoản chi cá nhân M07 qua Trip/Booking/Activity, không lộ B và tách JPY/USD. preparation.spec.ts desktop/mobile PASS tạo, gỡ và liên kết lại. AC2 chờ thêm Visit ở 08.04b.

0345 · test_m04_sources_opt_in_visits_and_budget xác nhận khoản chi 25.20 USD có ba nguồn Trip + Activity + Visit, chỉ tính một lần, B không thấy ID Visit và không thể liên kết trái quyền. Kết hợp 0344 đã kiểm tra Booking, tách ngoại tệ và quyền chi riêng.
<!-- SECTION:NOTES:END -->

