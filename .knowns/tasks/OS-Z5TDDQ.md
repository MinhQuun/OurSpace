---
id: OS-Z5TDDQ
title: Stage15.01 — Kiểm chứng setup, migration và rollback cô lập
status: done
priority: high
labels:
  - stage15
  - handoff
createdAt: '2026-12-31T01:15:36.750Z'
updatedAt: '2026-12-31T01:32:57.007Z'
completedAt: '2026-12-31T01:32:57.007Z'
timeSpent: 0
---
# Stage15.01 — Kiểm chứng setup, migration và rollback cô lập

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Docs/00, Stage 15. Chỉ thao tác local, tách riêng quyền và chứng cứ tại đích. Xem Docs/BuildReports/Stage-15-Deployment-Handoff.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Đối chiếu SHA, Quality, lịch sử, checksum và quyền của baseline.
- [x] #2 Cài sạch, replay, upgrade có seed, kiểm allow/deny, dọn fixture, diễn tập rollback và ghi kết quả.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu SHA, Quality, lịch sử, checksum và quyền của baseline.
Cài sạch, replay, upgrade có seed, kiểm allow/deny, dọn fixture, diễn tập rollback và ghi kết quả.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
31/12/2026, 0e853b25 (dc6df75f). Kiểm chứng local PASS, replay và upgrade 0003→0004 giữ hai account, bản cũ 4 entry, xác nhận xóa đúng DB fixture. PG 5/5, restore 67b4dff47843 PASS 7+10. review_stage15 ACCEPT riêng migration/restore local. Xem Docs/BuildReports/Stage-15-Deployment-Handoff.md. Không cấp quyền cho đích.
<!-- SECTION:NOTES:END -->

