---
id: OS-QPGKAQ
title: Stage13.10 — M10 Inbox hợp nhất và quyền nguồn
status: done
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:30:46.573Z'
updatedAt: '2026-12-29T13:46:56.221Z'
completedAt: '2026-12-29T08:40:48.388Z'
timeSpent: 0
---
# Stage13.10 — M10 Inbox hợp nhất và quyền nguồn

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-06 / D26–29 / AC55–66 / QA15,19–20. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Producer M01–10, deep link kiểm lại ACL, stale và read tách domain
- [x] #2 Định danh retry không gộp Approval/Settlement/security, không preview Private
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Producer M01–10, deep link kiểm lại ACL, stale và read tách domain. Định danh retry không gộp Approval/Settlement/security, không preview Private. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
13.06 DONE: 0419 notification_row_visible unifying list/count/read/read_all/hide/open across M01-M10 (incl. M08 active/reveal_policy + canonical fields, M09 notification_visible), /api/notifications/open, NotificationsPanel safeHref (allows M09 query/hash, blocks //), 409 recovery, data.updated===false handling. Stage13 Notification Reviewer Pass 2 ACCEPT. M10NotificationsTests 2/2 (18.720s), m09 10/10 (78.658s), M08 4/4 (64.932s) + 2/2 (32.929s), M05 2/2, M06 1/1 (19.094s), Vitest 72/72 417/417 (3.70s), requirements 18/18 (1.157s), E2E 4/4 desktop+mobile (11.3s), build 175 routes (1m4s).

Đối chiếu Quality #807, da1f0ae662ff3c6bfb6de7d1d9ef938b74ab00f0, 29/12/2026. 0419, M10NotificationsTests, notifications.spec.ts và CoupleInteractionTests.test_h_notifications_quiet_hours_coalescing_and_revocation. Read tách khỏi Opened, xác thực lại ACL, chống gửi trùng.
<!-- SECTION:NOTES:END -->

