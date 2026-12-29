---
id: OS-4FFT4B
title: Stage12.06 — M09 History, 30-day Trash, Export và Backup/Restore
status: done
priority: high
labels:
  - stage12,m09,p0
createdAt: '2026-12-29T03:04:50.431Z'
updatedAt: '2026-12-29T05:48:33.062Z'
completedAt: '2026-12-29T05:48:33.062Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - P0-M09-07
  - D22
  - CI-12
  - CI-14
---
# Stage12.06 — M09 History, 30-day Trash, Export và Backup/Restore

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M09-07 · D22 · CI-12,CI-14 · BR-M09-18,20–22,53 · AC-M09-54–58 · Trash 30 ngày đồng bộ M09/M10, restore đúng quyền không phát lại New Comment, revision body chỉ tác giả active, export recheck khi tải, backup/restore giữ ID/thread/mode/audit.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Comment soft-delete vào Trash 30 ngày đồng bộ M10/M09; chặn purge sớm và purge sau restore; restore đúng author/quyền/trạng thái nguồn, không phát lại thông báo hay tăng counter giả
- [ ] #2 Tách tombstone cấu trúc thread khỏi body đã xóa (scrub khi purge); lịch sử revision body chỉ cho tác giả khi comment active
- [ ] #3 Export recheck ACL + hash khi tạo và khi tải; Backup/Restore diễn tập trên DB synthetic giữ source ID, root/parent, tác giả, revision, reaction uniqueness, mode, preferences, audit và deletion state
<!-- AC:END -->

