---
id: OS-NZN7NT
title: Stage05.39 — M01 Photobook library archive and restore controls
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - archive
  - lifecycle
createdAt: '2026-12-08T08:07:07.736Z'
updatedAt: '2026-12-08T08:39:26.126Z'
completedAt: '2026-12-08T08:39:26.126Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md
fulfills:
  - PB-01
  - AC-M01-14
---
# Stage05.39 — M01 Photobook library archive and restore controls

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Expose the already-approved Photobook archive and restore lifecycle in the owner’s library, including archived-state discovery and privacy-correct per-book action permissions. Keep lifecycle mutations on the existing versioned authenticated API; do not alter retention or permanent-purge policy.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Only owners can discover archived books; shared readers and editors receive only books allowed by existing library authorization.
- [x] #2 The library offers an Archived view and owner-only Archive/Restore actions backed by the existing versioned lifecycle endpoint.
- [x] #3 Archive and restore require explicit confirmation, retain retry-safe command IDs, refresh library state after success, and show accessible feedback on conflict or failure.
- [x] #4 Focused UI/service tests, lint, and typecheck pass; changes are reviewed for unrelated files and secrets before commit and push.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented owner-scoped archived discovery and desktop/mobile library archive/restore controls. Validated: npm lint, typecheck, 216 Vitest tests, 18 requirements tests, 92 DB integration tests, production build, and targeted desktop/mobile Playwright tests all passed. A first E2E attempt against the existing local DB revealed migration checksum drift at 0161; preserved that database and reran against an isolated fully migrated local DB.

Committed as 49ab10d and pushed to origin/master; remote SHA verification and CI status will be recorded in Docs/03_OURSPACE_BUILD_REPORT.md.
<!-- SECTION:NOTES:END -->

