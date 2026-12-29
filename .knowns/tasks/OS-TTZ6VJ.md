---
id: OS-TTZ6VJ
title: Stage13.14 — M10 Tạm ngừng và yêu cầu xóa tài khoản
status: done
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:31:05.494Z'
updatedAt: '2026-12-29T09:09:21.604Z'
completedAt: '2026-12-29T09:09:21.604Z'
timeSpent: 0
---
# Stage13.14 — M10 Tạm ngừng và yêu cầu xóa tài khoản

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-09 / D36,39 / AC87–89 / QA30. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Phân biệt Deactivate, Delete và Disconnect, step-up và trạng thái xử lý thật
- [ ] #2 Không cascade Partner, chặn quyền cũ khi đăng ký lại, giữ OP-01/02 an toàn
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Phân biệt Deactivate, Delete và Disconnect, step-up và trạng thái xử lý thật. Không cascade Partner, chặn quyền cũ khi đăng ký lại, giữ OP-01/02 an toàn. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

