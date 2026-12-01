---
id: OS-TWHM0K
title: Stage04 — Album cover reference and authorization
status: done
priority: medium
labels: []
createdAt: '2026-11-30T06:46:20.828Z'
updatedAt: '2026-11-30T06:49:09.864Z'
completedAt: '2026-11-30T06:49:09.864Z'
timeSpent: 0
---
# Stage04 — Album cover reference and authorization

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.98: ML-06/EX-M02-34 versioned coverRef command and ACL-safe read fallback; no implicit sharing/copy or cascade media mutation.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Versioned cover set/clear uses current album editor authorization and readable media.
- [x] #2 Read cover returns no reference when album/media inaccessible or media trashed; private cover never implicitly shared.
- [x] #3 Actual DB retry/conflict/privacy/fallback tests pass; no media/membership mutation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
New migration0135 nullable cover_media_id FK, set_album_cover with lock_album_edit+media ACL and receipts/revisions, read_album_cover scalar filtered by both ACLs. Real PG test including share album without media, grant/revoke media, trash fallback, clear and stale version. Then checks/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/migration checksums PASS; PG cover10.549s + metadata9.301s PASS. PUSHED bc656e3875b2df9a06e7497daafb9e52d9ce35c8; origin/master SHA exact.
<!-- SECTION:NOTES:END -->

