---
id: OS-C8DPNT
title: Stage08.05 — M04 Archive, 30-day Trash, Basic Export and isolated Backup/Restore
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:48.776Z'
updatedAt: '2026-12-26T04:09:43.618Z'
completedAt: '2026-12-26T04:09:43.618Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-09,AC-M04-55,AC-M04-62,AC-M04-63,AC-M04-64,AC-M04-68
---
# Stage08.05 — M04 Archive, 30-day Trash, Basic Export and isolated Backup/Restore

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-07, P0-M04-08. D22. AC-M04-09,55,62..64,68. TP-18.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Distinguish Archive, Cancel and 30-day Trash; purge/restore never cascade-delete M01/M02/M03/M05/M07 sources and never resurrect revoked grants.
- [x] #2 Permission-filtered Basic Export (JSON) and isolated DB Backup/Restore drill preserve IDs, valid links and report missing/revoked references.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
08.05b D22 + TP-18 AC09,55,62–64,68 cùng OS-RB5MSZ AC2. Dùng Trash Center, phục hồi riêng tư trong 30 ngày, kiểm tra lại refs và file, purge không xóa dây chuyền. Export JSON dựng dữ liệu khi download, DR pg_dump/restore DB synthetic cô lập. PG + browser hai thiết bị.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Chờ Quality và review. Bằng chứng local 08.05b: migration 0347, test_m04_recovery_export_archive_restore_and_expiry có pg_dump/pg_restore kiểm tra ID, version, ACL và metadata. PG chọn lọc 5/5. recovery.spec.ts qua 2/2 desktop/mobile kiểm tra tệp, mất Place, khôi phục riêng tư, purge giữ nguồn và dọn Storage.

26/12: Independent review (6157f636) ACCEPT; PG recovery (pg_dump/pg_restore) + recovery.spec.ts desktop/mobile PASS; archive/trash/restore/export xac minh day du.
<!-- SECTION:NOTES:END -->

