---
id: OS-37NHGF
title: Stage12.05 — M09 Notifications, Preferences, Quiet Hours và OP-07
status: done
priority: high
labels:
  - stage12,m09,p0
createdAt: '2026-12-29T03:04:50.129Z'
updatedAt: '2026-12-29T05:48:32.691Z'
completedAt: '2026-12-29T05:48:32.691Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - P0-M09-06
  - D11
  - D12
  - D13
  - CI-09
  - CI-10
---
# Stage12.05 — M09 Notifications, Preferences, Quiet Hours và OP-07

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M09-06 · D11–D13 · CI-09,CI-10 · DEC-07 · OP-07 · BR-M09-36–43 · AC-M09-34–40 · Tích hợp M10 Notification Center dùng chung, preferences theo loại, Quiet Hours + timezone, tách commit khỏi dispatch, chống trùng và gộp reaction, ghi rõ POLICY_BLOCKED OP-07.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Tích hợp vào /account/notifications dùng chung M10 với 4 loại m09_comment, m09_reply, m09_mention, m09_reaction và Quiet Hours theo timezone
- [ ] #2 Lỗi dispatch thông báo không rollback Comment/Reaction đã lưu; đọc thông báo không đánh dấu M08 Letter/Capsule Opened; gộp reaction chưa đọc và chống trùng theo event identity
- [ ] #3 Recheck ACL khi list/count và khi mở /interactions/open/[id]; mất quyền thì ẩn preview/title/actor; ghi rõ OP-07 POLICY_BLOCKED cho tham số chưa duyệt
<!-- AC:END -->

