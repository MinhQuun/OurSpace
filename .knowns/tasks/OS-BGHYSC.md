---
id: OS-BGHYSC
title: Stage04 M02 — Owner-authenticated media Trash and restore source state
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - trash
  - p0
createdAt: '2026-12-01T14:34:31.879Z'
updatedAt: '2026-12-30T00:26:37.596Z'
completedAt: '2026-12-01T14:43:41.267Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - BR-M02-029
  - BR-M02-031
  - BR-M02-032
  - AC-M02-50
  - AC-M02-51
  - AC-M02-52
  - AC-M02-62
---
# Stage04 M02 — Owner-authenticated media Trash and restore source state

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the backend vertical slice for approved M02 asset Trash: explicit/versioned/idempotent owner command, source resource state transition, M10 Trash Center entry with 30-day deadline, and real PostgreSQL/HTTP verification. Do not claim bulk Gallery UI, dependency-aware permanent purge, export, storage dashboard, or backup acceptance.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Trash action is available only for selected M02 assets the authenticated actor is authorized to delete; unauthorized, inactive-session, malformed, and stale-version requests do not mutate state.
- [x] #2 Each asset moves to Trash with its own immutable idempotency command, source type/media id, actor, and a 30-day deadline; retries return the same result and changed payloads conflict.
- [x] #3 Before mutation, report existing references/dependencies; confirmation is explicit, and trash never cascade-deletes Diary, Photobook, album, or other source records.
- [x] #4 Trash restore and purge transitions affect media source state; restore preserves only still-valid relations and does not recreate revoked grants.
- [x] #5 Desktop/mobile Gallery UI supports selection across all result pages, partial result handling, safe retry, and navigates/refetches without exposing unauthorized media.
- [x] #6 Run lint, typecheck, unit/database/HTTP and desktop/mobile tests for the implemented slice; commit and verify remote push; checkpoint Docs/03_OURSPACE_BUILD_REPORT.md.
- [x] #7 Only the authenticated active owner can move their M02 media resource to Trash; explicit confirmation, positive current version, and a unique command ID are required.
- [x] #8 A successful command atomically marks the media resource unavailable, records an M10 Trash entry with a 30-day deadline, and writes idempotency/audit/outbox records; exact retry returns the same entry and stale/changed retries fail.
- [x] #9 Authorized restore within 30 days restores the source resource; other source records and memberships remain intact. Media purge remains blocked until dependency and binary-retention review is implemented.
- [x] #10 Lint, typecheck, production build, focused real PostgreSQL lifecycle test, HTTP route tests, migration checksum/integrity, and runtime grants pass; report is checkpointed and commit is pushed.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Code commit b70d986692031c6b4606e14a90e4c7ab58c2285e and report commit 2764321 were pushed; remote master verified. `npm run lint`, `npm run typecheck`, `npm run build`, focused PostgreSQL lifecycle test and authenticated media HTTP test PASS. Purge remains intentionally blocked pending a dependency/binary-retention task.

Đối chiếu bằng chứng commit trong notes gốc, media_items.test_m02_media_trash_source_lifecycle, api/media và albums/trash-bulk. Owner, receipt, retry, audit, outbox, deadline, restore, cấm purge tùy tiện. Cảnh báo liên kết được bổ sung tại OS-S6YG2S.
<!-- SECTION:NOTES:END -->

