---
id: OS-C1AN87
title: Stage05.14 — M01 Diary media usage and media-only Publish
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - diary
  - media
  - authorization
  - versioning
createdAt: '2026-12-06T02:41:57.017Z'
updatedAt: '2026-12-06T03:00:43.709Z'
completedAt: '2026-12-06T03:00:43.709Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md
fulfills:
  - BR-DI-003
  - BR-DI-004
  - AC-52
  - D09
---
# Stage05.14 — M01 Diary media usage and media-only Publish

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement real M02 media references for M01 Diary without copying or exposing source bytes. BRD anchors: BR-DI-001..005, DI-02, BR-DI-003, BR-DI-004, AC-52, D09. Extend current M02 consumer authorization so Diary resources resolve by M01 Diary identity, add version-fenced/idempotent attach and unlink contracts plus current-ACL attachment reads, and allow Publish only when non-empty text or at least one active readable media link exists. Preserve source media on unlink and keep Diary private by default. This is the server/database slice; follow with an independently tested editor media-picker UI task. Do not claim complete Diary P0.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Diary media usage is private by default and reads/writes are limited to the current authorized Diary owner; M02 source media is included only when current ACL permits it.
- [x] #2 Attach uses M02 usage links (no binary copy), is command-idempotent and increments a version-fenced Diary revision; exact retries succeed and stale/altered retries conflict.
- [x] #3 Unlink revokes only the selected Diary usage reference, is version-fenced/idempotent, and leaves the M02 media, variants, and binaries intact.
- [x] #4 Publish rejects a Diary with neither meaningful text nor an active readable media link, and accepts media-only content without changing Diary privacy.
- [x] #5 Fresh PostgreSQL and authenticated HTTP/service regressions cover access denial/no metadata leakage, retry/conflict behavior, media-only Publish, unlink retention, and revoked/deleted source filtering.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect installed Next.js and repository conventions plus the M02 usage-link contract and Diary API. 2. Add an additive migration for Diary as an M01 M02-usage consumer, atomic version-fenced attach/unlink, current-ACL reads, and media-aware Publish. 3. Add Diary service/HTTP endpoints with strict validation and allowlisted errors. 4. Add randomized PostgreSQL and HTTP/service regressions for owner/privacy, idempotency, version conflict, media-only Publish, unlink/source retention, and revoked source access. 5. Run lint, typecheck, relevant tests, requirements, database integration and build; inspect diff for secrets, commit/push, then update Build Report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented additive migrations 0201/0202 for M01 Diary owner-only M02 usage-link ACL, version-fenced attach/unlink commands, M02-owned current-ACL media reads, and media-aware Publish. Added authenticated GET/POST/DELETE /api/diary/[entryId]/media, service validation/error mapping, runtime RPC allowlist, unit and HTTP tests, plus fresh PostgreSQL tests for privacy, retries/altered retries, stale versions, media-only Publish, unlink retention, unauthorized access, and soft-deleted source filtering. Verified: lint, typecheck, full Vitest 33 files/156 tests, requirements 18/18, fresh PostgreSQL regressions 3/3 (including final Diary-media run), and production build 107 pages. This closes only the Stage05.14 server/database slice; Diary editor picker UI remains a follow-on task and Diary P0 is not complete.
<!-- SECTION:NOTES:END -->

