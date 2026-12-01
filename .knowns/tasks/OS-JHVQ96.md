---
id: OS-JHVQ96
title: Stage04 — Album Trash lifecycle integration
status: done
priority: medium
labels: []
createdAt: '2026-11-30T11:42:24.854Z'
updatedAt: '2026-11-30T11:48:47.615Z'
completedAt: '2026-11-30T11:48:47.615Z'
timeSpent: 0
---
# Stage04 — Album Trash lifecycle integration

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.101: UC-M02-09/AC-M02-20 owner-confirmed trash, 30-day restore through M10, preserve media/memberships and never revive revoked grants. Integrate source transitions rather than reference-only success.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Confirmed owner trash hides album, records30-day deadline and leaves media/memberships unchanged; exact retry/stale/foreign/editor denied appropriately.
- [x] #2 Trash Center restore restores source album and current rights only; expired restore denied.
- [x] #3 Album purge removes album data/memberships while preserving original media; cannot purge an already restored album.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
SQL0136 owner trash command with account/session/resource locking and receipt. Scoped M02 album transition trigger integrates M10 restore/purge, preserving grants on restore and no media cascade. Actual PG lifecycle tests including revoked grant, retention, duplicate command and source purge. Then lint/typecheck/checksums/scan/commit/push. API/UI separate.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Real PG lifecycle PASS10.415s; lint/typecheck/migration checksums/secret diff checks PASS. PUSHED f7e1ff3574b688607b3c1c6daf34e6ed6a741db1; origin/master exact SHA verified. HTTP/UI next.
<!-- SECTION:NOTES:END -->

