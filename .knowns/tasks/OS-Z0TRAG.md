---
id: OS-Z0TRAG
title: Stage13.02 — M10 Khôi phục từng mục và liên kết
status: done
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:29:46.722Z'
updatedAt: '2026-12-29T06:51:02.920Z'
completedAt: '2026-12-29T06:51:02.920Z'
timeSpent: 0
---
# Stage13.02 — M10 Khôi phục từng mục và liên kết

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-07 / D32 / AC74–75 / QA24. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Nguồn thiếu không báo khôi phục giả, không hồi sinh ACL hoặc Event
- [x] #2 Kiểm tra quyền, xung đột, tombstone và retry từng domain
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Nguồn thiếu không báo khôi phục giả, không hồi sinh ACL hoặc Event. Kiểm tra quyền, xung đột, tombstone và retry từng domain. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Milestone 13.01 DONE (0414_platform_trash_retention.sql: trip_trash_manifest_valid, trash_item_purgeable, guard_trash_transition khóa FOR UPDATE OF c). Stage13 Trash Reviewer: ACCEPT (REV-0100 VERIFIED_FIXED). Bằng chứng: test_m04_recovery_export_archive_restore_and_expiry PASS (không dùng ROLLBACK thủ công, command_receipts=0), test_m06_recovery_search_insights_export_and_restore PASS (QA-24 không tạo Event ảo/hồi sinh ACL), test_trash_retention_boundary_and_manifest_guard PASS (1/1, 15,269s), ST-21 E2E retest 18/18 PASS (58,7s).
<!-- SECTION:NOTES:END -->

