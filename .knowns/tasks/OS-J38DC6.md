---
id: OS-J38DC6
title: Stage12.04 — M09 Mentions, Activity Feed và Comment Search theo ACL
status: done
priority: high
labels:
  - stage12,m09,p0
createdAt: '2026-12-29T03:04:49.825Z'
updatedAt: '2026-12-29T05:48:32.308Z'
completedAt: '2026-12-29T05:48:32.308Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - P0-M09-03
  - D09
  - D10
  - D21
  - CI-07
  - CI-08
  - CI-11
---
# Stage12.04 — M09 Mentions, Activity Feed và Comment Search theo ACL

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M09-03 · D09,D10,D21 · CI-07,CI-08,CI-11 · BR-M09-26–35 · AC-M09-31–33,47,49,51–53 · Mention chỉ partner có quyền xem nguồn, dedup mention, Edit không ping lại mention cũ, Feed phân trang ổn định + Search lọc quyền trước snippet/facet/count.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Mention chỉ gợi ý và cho phép tài khoản partner còn quyền xem nguồn; mention không cấp quyền; mention lặp chỉ tạo 1 thông báo; edit không ping lại mention cũ
- [ ] #2 Activity Feed chỉ chứa tương tác được phép, phân trang keyset (occurred_at,id), kiểm tra lại ACL mỗi trang và khi mở link
- [ ] #3 Comment Search chỉ tìm comment active trên nguồn còn quyền, lọc ACL trước khi trả kết quả/snippet/facet/count; không lộ body đã xóa hoặc revision cũ
<!-- AC:END -->

