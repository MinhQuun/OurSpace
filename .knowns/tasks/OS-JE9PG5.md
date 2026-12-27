---
id: OS-JE9PG5
title: Stage11.08 — M08 Lịch sử, thùng rác, xuất và phục hồi
status: in-progress
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:32.552Z'
updatedAt: '2026-12-27T14:35:13.948Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.08 — M08 Lịch sử, thùng rác, xuất và phục hồi

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-08 · AC-M08-78–83 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Audit an toàn, Trash ≥30 ngày, quyền khi tạo và giao export. QA 16
- [ ] #2 Backup/restore bảo toàn snapshot và trạng thái, DEC-01, OP-01/02. QA 15,19
- [ ] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Audit an toàn, Trash ≥30 ngày, quyền khi tạo và giao export. QA 16. Backup/restore bảo toàn snapshot và trạng thái, DEC-01, OP-01/02. QA 15,19. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.01 · 0374 và 0378. test_d PASS với revoke sau export và idempotent Restore. Còn recovery drill, quyền và trạng thái từng người, OP-01/02. Chi tiết trong Docs/BuildReports/Stage-11-Special-Moments.md. Chờ review độc lập.
<!-- SECTION:NOTES:END -->

