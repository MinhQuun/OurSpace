---
id: OS-W8E6A7
title: Stage09.06 — M06 Search, Insights, Export và khôi phục
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:50.738Z'
updatedAt: '2026-12-26T13:29:08.776Z'
completedAt: '2026-12-26T13:29:08.776Z'
timeSpent: 0
---
# Stage09.06 — M06 Search, Insights, Export và khôi phục

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-08 · AC-M06-24,68–72. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Lọc và xuất có cấu trúc theo quyền giao file, không lộ qua thông báo hay thống kê
- [x] #2 S08 Archive, Trash 30 ngày, Restore và pg_dump/pg_restore giữ ID, không cascade
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
09.06 · D20,D22,D24 · P0-M06-08 · AC24,68-72 · S08. Migration 0355: export_requests, trash_contents, tích hợp account_platform.trashed_items (30 ngày, restore về Private không hồi sinh grant, purge không cascade), search đa điều kiện ACL-first, insights trung tính không tính thiếu thành 0%, export job kiểm quyền lúc giao file. BG-13 trung thực chờ M07. Kiểm thử PG + pg_dump/pg_restore + E2E desktop/mobile.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
09.06 PASS local: migration 0355 fresh x2 (356, 3.81s) + upgrade from 0354 x2 (5.76s); PG 17/17 (16/16 task-230 + test_m06_recovery_search_insights_export_and_restore 24.241s sau khi doi tham so item_key tranh trung cot goals.target, gom pg_dump/pg_restore + S08); lint 40.41s (+targeted eslint sau role=note), typecheck 8.85s, unit 391/391 (6.91s), req 18/18 (2.56s), recovery:artifact 4/4 (0.95s), build 136 routes (12s); E2E 44/44 desktop/mobile (98.34s).
<!-- SECTION:NOTES:END -->

