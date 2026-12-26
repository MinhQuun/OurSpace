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
updatedAt: '2026-12-26T16:32:36.882Z'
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
<!-- SECTION:NOTES:END -->

