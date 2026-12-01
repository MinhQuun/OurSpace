---
id: OS-PSRKHP
title: Stage04 — Preserve trusted EXIF capture metadata during upload
status: done
priority: high
labels:
  - stage04
  - m02
  - metadata
  - captured-date
createdAt: '2026-12-01T11:48:21.434Z'
updatedAt: '2026-12-01T11:59:20.842Z'
completedAt: '2026-12-01T11:58:30.551Z'
timeSpent: 0
---
# Stage04 — Preserve trusted EXIF capture metadata during upload

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Acceptance Criteria:
- Extract only EXIF DateTimeOriginal from validated uploaded images; no EXIF or malformed metadata remains unknown.
- Preserve the file-local date/time and explicit offset separately; timezone-missing values do not gain a fabricated offset or use upload time.
- Persist source provenance through an owner/session-authorized, idempotent database function.
- Tests cover parsing, unknown/invalid values, retry, owner isolation, and database constraints.
- Lint, typecheck, unit tests, and migration/ACL integration pass; commit is pushed and Build Report records evidence.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Extract only EXIF DateTimeOriginal from validated uploaded images; missing or malformed metadata stays unknown.
- [x] #2 Preserve file-local timestamp, optional explicit timezone offset, and EXIF provenance without substituting upload time.
- [x] #3 Persist metadata through an owner/session-authorized idempotent database operation.
- [x] #4 Verify parser, upload retry, unknown/null behavior, owner isolation, and conflict behavior with tests.
- [x] #5 Pass lint, typecheck, focused unit tests, database migration/ACL integration, and build; push implementation and record evidence.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation pushed as 3617a9c53aa14359dd274076ed4d22c631d29020. Evidence: 11 focused Vitest tests passed; PostgreSQL migration/authorization integration passed including unknown-date null, retry idempotency, owner denial and conflict; explicit runtime grant verified (EXECUTE=true, table SELECT=false); lint, typecheck, build, requirements tests, Python compilation, local migration/checksum validation and diff checks passed. Gallery captured-date filtering is tracked separately as OS-9TZMX5.
<!-- SECTION:NOTES:END -->

