---
id: OS-Q8XNFN
title: Stage08.04 — M04 Packing list and Preparation checklists collaboration
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:45.050Z'
updatedAt: '2026-12-25T15:31:50.385Z'
completedAt: '2026-12-25T15:31:50.385Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-35,AC-M04-36,AC-M04-37,AC-M04-38,AC-M04-39,AC-M04-40
---
# Stage08.04 — M04 Packing list and Preparation checklists collaboration

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-04. D14. AC-M04-35..40. TP-12.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Create/edit/assign/check/restore Packing and Preparation items with independent concurrent ticks, due-date warnings and change history.
- [x] #2 Copy checklist resets done/packed by default and strips restricted data; completing 100% never auto-transitions Trip to Ready.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
08.04a · D14–16, AC35–44. Checklist theo item có phiên bản và copy reset. M07 personal expense, lọc ACL từng nguồn, unique ID và currency. Kiểm tra PostgreSQL và A/B desktop/mobile.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0344 + /api/trips preparation + TP-12. PostgreSQL test_m04_checklist_progress_and_expense_ownership PASS. preparation.spec.ts desktop/mobile A6+B4, tick khác mục, phân công, sửa, quá hạn, xóa/khôi phục, 10/10 vẫn Planning, sao chép 0/10. Lịch sử qua log_history.
<!-- SECTION:NOTES:END -->

