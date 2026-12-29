---
id: OS-ZCWA61
title: Stage13.12 — M10 Storage và xuất dữ liệu theo quyền
status: done
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:30:55.931Z'
updatedAt: '2026-12-29T13:47:06.877Z'
completedAt: '2026-12-29T08:59:59.779Z'
timeSpent: 0
---
# Stage13.12 — M10 Storage và xuất dữ liệu theo quyền

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-07 / D30 / AC67–69,76–77,85 / QA21,25. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 ST-18/19, My và Shared theo domain có manifest và file thật
- [x] #2 Kiểm lại quyền lúc giao, loại credential, Private và Sealed trái quyền
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. ST-18/19, My và Shared theo domain có manifest và file thật. Kiểm lại quyền lúc giao, loại credential, Private và Sealed trái quyền. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Đối chiếu Quality #807, da1f0ae662ff3c6bfb6de7d1d9ef938b74ab00f0, 29/12/2026. 0420, M10StorageExportBackupTests, export.spec.ts, storage-backup.spec.ts, test_account_export_artifact_retry_bytes_and_access. Đã đối chiếu quyền khi phát file và revoke giữa hai bước.
<!-- SECTION:NOTES:END -->

