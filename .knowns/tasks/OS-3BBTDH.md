---
id: OS-3BBTDH
title: Stage09.01 — M06 Wish cá nhân và chia sẻ
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:26.974Z'
updatedAt: '2026-12-26T08:29:38.860Z'
completedAt: '2026-12-26T08:29:38.860Z'
timeSpent: 0
---
# Stage09.01 — M06 Wish cá nhân và chia sẻ

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-01 · AC-M06-01–05,11–12,73. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Tạo nhanh, sửa, Fulfilled, archive, lọc và retry đúng trên desktop/mobile
- [x] #2 ACL theo vai trò, revoke và disconnect được kiểm tra tại DB và HTTP
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Migration bucket_list, ACL M10, API và UI /bucket-list. Kiểm thử runtime PostgreSQL và hai phiên desktop/mobile trên DB synthetic.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
AC1: wishes.spec.ts desktop + mobile 4/4, model.test.ts 2/2, tạo tên, sửa, Fulfilled, archive, lọc, lỗi mạng, retry. AC2: test_m06_wish_roles_replay_and_frozen và HTTP A/B Viewer, Editor, revoke, disconnect, 403 và giữ bản nhập. 0349, DB synthetic ourspace_m06_0901a. Ảnh M02 thuộc OS-3601EV.
<!-- SECTION:NOTES:END -->

