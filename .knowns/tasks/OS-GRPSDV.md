---
id: OS-GRPSDV
title: Stage09.03 — M06 Task, Milestone và cộng tác
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:36.079Z'
updatedAt: '2026-12-26T10:02:51.314Z'
completedAt: '2026-12-26T10:02:51.314Z'
timeSpent: 0
---
# Stage09.03 — M06 Task, Milestone và cộng tác

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-04 · AC-M06-25–34,65–67. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 CRUD, giao việc, đổi mốc, reorder, Undo, mẫu số và lịch sử đúng
- [x] #2 S07 hai phiên, conflict, revoke và disconnect chặn ghi trái quyền
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
09.03 · Rà tiếp thay đổi dở dang 0351 và UI, sửa lỗi DB, kiểm tra phân quyền, phiên bản và đồng thời, bổ sung test desktop/mobile S02, S05, S07.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0351 · test_m06_work_milestones_tasks_concurrency_acl kiểm tra mẫu số, gỡ mốc, chuyển, reorder ID, assignee, ACL và đóng băng. tasks.spec.ts S07 và Contributor 4/4 desktop/mobile, hai phiên đồng thời, xung đột target và thu hồi quyền trước khi lưu. Xem report 09.03.
<!-- SECTION:NOTES:END -->

