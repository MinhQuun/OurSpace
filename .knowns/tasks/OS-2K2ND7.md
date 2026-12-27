---
id: OS-2K2ND7
title: Stage10.09 — M07 Currency và FX snapshots
status: done
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:22.378Z'
updatedAt: '2026-12-27T04:11:20.850Z'
completedAt: '2026-12-27T04:11:20.850Z'
timeSpent: 0
---
# Stage10.09 — M07 Currency và FX snapshots

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-09 · AC-M07-04,43,61–65 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Không cộng chéo, tỷ giá thủ công, hai bên đồng thuận, OP-04.
- [x] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
OP-04 RESOLVED (PO-delegated 2026-12-27): Exact currency minor units (0 for VND/JPY/KRW, 2 for USD/EUR/etc., numeric/BigInt, no float); non-divisible splits preview remainder and require explicit remainderAssignee (no auto-assign); manual FX snapshots only, missing FX or non-integer residue stays fxIncomplete=true / convertedTotal=null, cross-currency settlement requires mutual consent with fxRemainder=0. Verified at 43ef16ac (M07 Independent Reviewer ACCEPT + Quality #792 PASS).
<!-- SECTION:NOTES:END -->

