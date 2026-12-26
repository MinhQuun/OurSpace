---
id: OS-YGK8QN
title: Stage09.01 — M06 Collections và quyền thành viên
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:28.535Z'
updatedAt: '2026-12-26T08:29:42.173Z'
completedAt: '2026-12-26T08:29:42.173Z'
timeSpent: 0
---
# Stage09.01 — M06 Collections và quyền thành viên

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-01 · AC-M06-06–09. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Nhiều membership, thêm đồng thời, sắp xếp và gỡ không mất Wish
- [x] #2 B không thấy Wish Private hay số lượng ẩn qua Collection chung, xóa Collection giữ Wish
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Migration bucket_list, ACL M10, API và UI /bucket-list. Kiểm thử runtime PostgreSQL và hai phiên desktop/mobile trên DB synthetic.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
AC1: test_m06_collection_visibility_order_and_concurrency kiểm tra hai phiên thêm cùng lúc, swap theo ID, không trùng, gỡ và restore. AC2: so sánh toàn bộ JSON B trước/sau khi thêm Wish riêng. collections.spec.ts desktop và mobile 2/2, gỡ và xóa không mất Wish. 0349, DB synthetic ourspace_m06_0901a.
<!-- SECTION:NOTES:END -->

