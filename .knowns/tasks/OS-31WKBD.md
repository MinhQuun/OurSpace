---
id: OS-31WKBD
title: Stage10.03 — M07 Split và approval từng phiên bản
status: in-review
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:00.920Z'
updatedAt: '2026-12-27T02:02:22.647Z'
timeSpent: 0
---
# Stage10.03 — M07 Split và approval từng phiên bản

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-03 · AC-M07-11–13,15–21,74–75 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Bốn cách chia, preview phần dư, từ chối và stale approval không ghi nợ.
- [ ] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
10.02 PASS local: 4-way split (compute_split + split.ts 4/4), GS-01/02/07 (101001 VND -> 50501+50500, OP-04 fail-closed)/11/12, versioned approvals. Chờ review & CI.

10.06 · Migration 0363, budget_savings.py và financial-guards.spec.ts. Bản ghi theo phiên bản, từ chối xác nhận thay, race edit/approve một phiên thắng, nguồn và chứng từ không làm mất phần chờ. GS-07 chọn đích phần dư rõ ràng, OP-04 chưa duyệt quy tắc mặc định. Chờ review độc lập và CI đúng SHA.
<!-- SECTION:NOTES:END -->

