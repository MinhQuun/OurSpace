---
id: OS-8YZ97W
title: Stage13.09 — M10 Cá nhân hóa Home với nguồn thật
status: done
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:30:41.704Z'
updatedAt: '2026-12-29T13:46:53.182Z'
completedAt: '2026-12-29T08:00:35.789Z'
timeSpent: 0
---
# Stage13.09 — M10 Cá nhân hóa Home với nguồn thật

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-05 / D25 / AC54. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Chọn khối và lưu theo tài khoản qua thiết bị
- [x] #2 Đọc theo quyền nguồn, reload, stale, revoke, Frozen và empty
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Chọn khối và lưu theo tài khoản qua thiết bị. Đọc theo quyền nguồn, reload, stale, revoke, Frozen và empty. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
13.05 DONE: 0418 home_widget_preferences & read_home_dashboard (ACL+standard+M01 published snapshot/diary/M06 linked_progress/M05 ongoing multi-day excluding completed), HomeService, /api/home/{dashboard,widgets}, HomeDashboard UI. M10ProfileHomeTests 2/2 (27.121s), E2E 10/10 desktop+mobile (22.5s). Stage13 Profile Home Reviewer Pass 2 ACCEPT.

Đối chiếu Quality #807, da1f0ae662ff3c6bfb6de7d1d9ef938b74ab00f0, 29/12/2026. 0418, test_home_personalization_acl_filtering_and_isolation, home-personalization.spec.ts. Widget theo tài khoản, loại nguồn bị thu hồi và Secret.
<!-- SECTION:NOTES:END -->

