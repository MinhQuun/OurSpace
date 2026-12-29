---
id: OS-S09MDF
title: Stage13.01 — M10 Thời hạn Trash và quyền chuyển trạng thái
status: done
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:29:32.838Z'
updatedAt: '2026-12-29T06:51:02.244Z'
completedAt: '2026-12-29T06:51:02.244Z'
timeSpent: 0
---
# Stage13.01 — M10 Thời hạn Trash và quyền chuyển trạng thái

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-07 / D32 / AC74–75 / EX45. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Chặn purge sớm và phiếu đã restore, chặn restore hết hạn, bảo toàn quy tắc domain
- [x] #2 Trước, đúng và sau hạn có bằng chứng SQL và UI ST-21
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Chặn purge sớm và phiếu đã restore, chặn restore hết hạn, bảo toàn quy tắc domain. Trước, đúng và sau hạn có bằng chứng SQL và UI ST-21. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Milestone 13.01 DONE (0414_platform_trash_retention.sql + eligibility/service/trash-panel + provision_runtime). Stage13 Trash Reviewer: ACCEPT (REV-0100 VERIFIED_FIXED; 4 MEDIUM đã sửa & xác minh lại). Bằng chứng: lint/typecheck PASS, eligibility.test.ts 7/7, test:requirements 18/18, build PASS (18,56s), integration_db.py 10/10 (220,7s) + retest test_trash_retention_boundary_and_manifest_guard 1/1 (15,269s dưới ourspace_runtime, biên 719h59m30s, command_receipts=0), M08 2/2 (29,2s), M09 2/2 (27,4s), ST-21 E2E 26/26 (77,4s) + retest 18/18 (58,7s) trên DB synthetic mới.
<!-- SECTION:NOTES:END -->

