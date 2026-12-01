---
id: OS-9TZMX5
title: Stage04 — Filter Gallery by captured date
status: todo
priority: high
labels:
  - stage04
  - m02
  - gallery
  - captured-date
createdAt: '2026-12-01T11:55:15.027Z'
updatedAt: '2026-12-01T11:59:23.400Z'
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
- [ ] #1 Expose captured-date filtering separately from upload-date and memory-date filters; never infer one date from another.
- [ ] #2 Exclude media with unknown capture date from captured-date results.
- [ ] #3 Combine capture-date filters with text, tag, favorite, type, uploader, album, and cursor scopes while rechecking ACL.
- [ ] #4 Interpret timezone-less EXIF by its preserved local calendar day and explicit offsets consistently.
- [ ] #5 Verify date boundaries, unknown dates, ACL exclusion, cursor binding, desktop/mobile, lint, typecheck, and build.
<!-- AC:END -->

