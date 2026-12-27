---
id: OS-31WKBD
title: Stage10.03 — M07 Split và approval từng phiên bản
status: done
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:00.920Z'
updatedAt: '2026-12-27T04:11:20.201Z'
completedAt: '2026-12-27T04:11:20.201Z'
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
- [x] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
OP-04 RESOLVED (PO-delegated 2026-12-27): Exact currency minor units (0 for VND/JPY/KRW, 2 for USD/EUR/etc., numeric/BigInt, no float); non-divisible splits preview remainder and require explicit remainderAssignee (no auto-assign); manual FX snapshots only, missing FX or non-integer residue stays fxIncomplete=true / convertedTotal=null, cross-currency settlement requires mutual consent with fxRemainder=0. Verified at 43ef16ac (M07 Independent Reviewer ACCEPT + Quality #792 PASS).
<!-- SECTION:NOTES:END -->

