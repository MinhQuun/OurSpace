---
id: OS-9TZMX5
title: Stage04 — Filter Gallery by captured date
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - captured-date
createdAt: '2026-12-01T11:55:15.027Z'
updatedAt: '2026-12-01T12:07:53.952Z'
completedAt: '2026-12-01T12:07:53.952Z'
timeSpent: 0
---
# Stage04 — Filter Gallery by captured date

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Acceptance Criteria:
- Gallery has distinct captured-date, upload-date, and memory-date filters; none is inferred from another.
- Missing capture dates never appear in a captured-date result.
- Captured-date filtering works together with existing text/tag/favorite/type/uploader/album/date scopes and cursor pagination.
- Search remains ACL-scoped and no-cache; timezone-less EXIF is filtered by preserved local calendar day, while offsets are interpreted consistently.
- Desktop/mobile tests cover date boundaries, unknown dates, ACL exclusion, and cursor binding; lint/typecheck/build pass.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Expose captured-date filtering separately from upload-date and memory-date filters; never infer one date from another.
- [x] #2 Exclude media with unknown capture date from captured-date results.
- [x] #3 Combine capture-date filters with text, tag, favorite, type, uploader, album, and cursor scopes while rechecking ACL.
- [x] #4 Interpret timezone-less EXIF by its preserved local calendar day and explicit offsets consistently.
- [x] #5 Verify date boundaries, unknown dates, ACL exclusion, cursor binding, desktop/mobile, lint, typecheck, and build.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation pushed as faaae1ce271da22e18d628c6a31a4a6c0449c115. PostgreSQL migration and runtime EXECUTE grant applied. Vitest 9 files / 36 tests PASS; desktop/mobile E2E 2/2 PASS, covering 51 matching results over cursor pagination, exact local capture-day boundaries including +07 offset, missing capture date, private other-account item, combined text/memory/upload/capture filters, and cursor invalidation on changed scope. Lint, typecheck, production build, requirements suite, and diff checks PASS.
<!-- SECTION:NOTES:END -->

