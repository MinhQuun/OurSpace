---
id: OS-QPGKAQ
title: Stage13.10 — M10 Inbox hợp nhất và quyền nguồn
status: todo
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:30:46.573Z'
updatedAt: '2026-12-29T06:30:48.901Z'
timeSpent: 0
---
# Stage13.10 — M10 Inbox hợp nhất và quyền nguồn

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-06 / D26–29 / AC55–66 / QA15,19–20. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Producer M01–10, deep link kiểm lại ACL, stale và read tách domain
- [ ] #2 Định danh retry không gộp Approval/Settlement/security, không preview Private
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Producer M01–10, deep link kiểm lại ACL, stale và read tách domain. Định danh retry không gộp Approval/Settlement/security, không preview Private. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

