---
id: OS-6B1VD9
title: Stage09.04 — M06 Hợp đồng đọc Savings M07
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:45.379Z'
updatedAt: '2026-12-27T03:58:57.521Z'
completedAt: '2026-12-27T03:58:57.521Z'
timeSpent: 0
---
# Stage09.04 — M06 Hợp đồng đọc Savings M07

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-06 · AC-M06-45–47. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 S04 đọc target, confirmed balance, currency và trạng thái thật theo ACL
- [x] #2 Không tạo ledger/balance M06, không lộ transaction hoặc cache khi mất quyền
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu §9.6 và UC-M07-17. Kiểm tra nguồn thật trước S04, không tạo ledger trong M06.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Verified at 43ef16ac0e81430a31058a00b500c807d744376c: M07 Independent Reviewer ACCEPT (0 CRITICAL/HIGH/P0-blocking MEDIUM) and Quality #792 PASS (https://github.com/MinhQuun/OurSpace/actions/runs/52050660507: postgres 22m 11s, application 20m 16s, verify 2s, total 22m 19s). Stage 09 / M06 Savings contract (0358 + LinkedProgress) S04/S08/revoke/multi-goal verified; Stage 09 is now DONE (15/15).
<!-- SECTION:NOTES:END -->

