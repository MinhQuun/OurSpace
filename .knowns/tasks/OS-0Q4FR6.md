---
id: OS-0Q4FR6
title: Stage04 — Versioned album metadata command
status: done
priority: medium
labels: []
createdAt: '2026-11-30T00:09:00.884Z'
updatedAt: '2026-11-30T00:12:03.637Z'
completedAt: '2026-11-30T00:12:03.637Z'
timeSpent: 0
---
# Stage04 — Versioned album metadata command

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.94: BRD M02 ML-06 edit album name/description with current editor authorization, optimistic concurrency and idempotent retry. Database slice; UI/API follow separately.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner can rename/update description; membership and media remain unchanged.
- [x] #2 Current shared editor allowed; viewer/revoked/frozen writes and retry denied.
- [x] #3 Stale concurrent updates rejected, exact retry has one audit/outbox and no second revision; changed command payload rejected.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add SQL0132 update_album_metadata with lock_album_edit, album version check and command receipt; test actual PostgreSQL owner/editor/viewer/concurrency/retry then lint/typecheck, scan, commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
SQL0132 implemented. Real PostgreSQL PASS8.121s checks owner/editor race one winner, immutable retry one audit/outbox, invalid/stale/viewer/revoked/disconnecting denials and unchanged media/membership rows. Lint/typecheck and migration checksums PASS. Database slice only.

PUSHED 778167fde9346911e4306be2a15088df08526030; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

