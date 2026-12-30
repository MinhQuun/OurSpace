---
id: OS-RBYCHJ
title: Stage04 — Gallery multi-select and per-item favorite batch
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - bulk-actions
createdAt: '2026-12-01T13:17:24.553Z'
updatedAt: '2026-12-30T00:24:58.239Z'
completedAt: '2026-12-01T13:28:53.268Z'
timeSpent: 0
fulfills:
  - P0-M02-02
  - BRD M02 ML-02
  - AC-M02-47
  - AC-M02-60
  - AC-M02-61
---
# Stage04 — Gallery multi-select and per-item favorite batch

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the missing ML-02 All Photos multi-selection workflow with an accessible selection count, select all within currently loaded ACL-filtered results, clear/exit selection, and per-item favorite/unfavorite batch actions. Batch results must be reported per media item; a failed item must not hide successful updates or block retry. Selection must not escape current gallery results or include unloaded/private items. Cover desktop and mobile; run relevant tests, lint, typecheck, build, then record evidence and commit/push.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Selection mode is available for non-album Gallery results; users can select/unselect visible loaded ACL-filtered media, select all currently loaded results, clear selection, and see a responsive selected count.
- [x] #2 Favorite and unfavorite batch actions reauthorize each selected resource through the existing detail/favorite contracts; one failure does not roll back other successful media.
- [x] #3 The UI reports successful/failed counts and failed media titles; it retains only failed media for retry and reuses exact command IDs after ambiguous transport failures.
- [x] #4 Desktop and mobile PostgreSQL-backed browser tests cover selection, partial failure, retry isolation, and persisted favorite state; lint/typecheck/build pass.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented and pushed in 0decbade45beb2329c6f8700cdf2f64ea3b3aeba; Build Report checkpoint cf60e56e4d75638273a123e0688fddde546e8dba was pushed and exact origin/master SHA verified. Lint/typecheck/build PASS. PostgreSQL-backed desktop/mobile Playwright 2/2 PASS with partial favorite failure and failure-only retry. Scope explicitly selects currently loaded ACL-filtered results; global select across unloaded pages remains follow-up.

Đối chiếu lại gallery/bulk-selection.spec.ts và api/media.spec.ts. Favorite từng tài khoản, chỉ retry mục lỗi, giữ lựa chọn. Phân trang toàn cục có kiểm tra riêng tại select-all-pagination.spec.ts.
<!-- SECTION:NOTES:END -->

