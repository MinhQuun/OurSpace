---
id: OS-DZWA3B
title: Stage10.05 — M07 Refund, adjustment và void
status: in-review
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:08.058Z'
updatedAt: '2026-12-26T16:37:31.404Z'
timeSpent: 0
---
# Stage10.05 — M07 Refund, adjustment và void

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-05 · AC-M07-13–14,28–30,40,76 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Giữ gốc, tái phân bổ có duyệt, đảo nợ sau settlement và kỳ hạch toán.
- [ ] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
10.03 PASS local: GS-05 (net 500k, A->B 50k, giữ settlement cũ), void guard AC-M07-78, refundStatus tách biệt, adjustment. Chờ review & CI.
<!-- SECTION:NOTES:END -->

