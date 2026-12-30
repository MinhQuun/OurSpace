---
id: OS-C08F3R
title: Stage04 — Gallery bulk Trash with safe per-asset retries
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - bulk-actions
  - trash
  - p0
createdAt: '2026-12-01T14:43:51.108Z'
updatedAt: '2026-12-30T00:26:34.661Z'
completedAt: '2026-12-01T14:58:28.861Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - BR-M02-029
  - BR-M02-032
  - AC-M02-50
  - AC-M02-51
  - AC-M02-52
---
# Stage04 — Gallery bulk Trash with safe per-asset retries

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Extend Gallery multi-select from Task04.128 so users can Trash selected media through the new owner-authorized /api/media/trash command. Keep per-media command IDs stable across uncertain retries, inspect current authorized version before issuing commands, report partial failures, refresh Gallery and preserve failed selection. Support selected IDs across all keyset pages and validate real desktop/mobile HTTP/DB behavior. This task does not implement media purge or claim all M02 P0.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An accessible Trash action appears only when Gallery has selected IDs; no item is trashed before a clear confirmation that explains the 30-day restore window.
- [x] #2 Each selected media ID gets an immutable command ID and current media version; retries reuse command IDs when the outcome may be unknown, and changed/stale data is not silently replayed.
- [x] #3 Batch processing reports successful and failed items, leaves only failures selected for retry, and refreshes affected Gallery state so trashed assets disappear from active collections.
- [x] #4 Unauthorized, revoked, stale, malformed, and cross-origin requests remain denied by the server for each asset; browser controls never replace database authorization.
- [x] #5 Desktop and mobile Playwright tests exercise single and 51+ cross-page selection, partial failure/retry, Trash center visibility/restore, and no horizontal overflow. Lint, typecheck, build, DB/HTTP tests, Git diff review, code commit + report checkpoint commits, remote verification pass.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Build Report checkpoint committed as a04151ba44a1f3277da356011c5142479683e1a9 and pushed to origin/master; remote refs/heads/master verified at exact SHA. Validation in Task04.130: lint, typecheck, build, diff check, PostgreSQL-backed Playwright desktop/mobile 2/2 PASS.

Đối chiếu 04.130 và albums/trash-bulk.spec.ts trên desktop/mobile. Xác nhận, 51+ ID, xử lý từng command, lỗi một phần, thử lại, Trash, Restore và quyền API.
<!-- SECTION:NOTES:END -->

