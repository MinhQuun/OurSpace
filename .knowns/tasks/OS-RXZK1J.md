---
id: OS-RXZK1J
title: Stage04 — Preserve existing grants when sharing again
status: done
priority: medium
labels: []
createdAt: '2026-11-30T00:00:21.827Z'
updatedAt: '2026-11-30T00:08:28.191Z'
completedAt: '2026-11-30T00:08:28.191Z'
timeSpent: 0
---
# Stage04 — Preserve existing grants when sharing again

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.93: repeated Share Existing with a fresh command/current version should reuse live grant without changing role/download permissions or duplicate failure.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Fresh repeated Share Existing succeeds using one live grant.
- [x] #2 Existing editor/download permission fields remain unchanged; revoked grants can be explicitly reissued.
- [x] #3 Actual PostgreSQL regression/checks pass and push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Reproduced current failure on second share with version2. New migration replaces only share_media grant insertion with existence guard under existing resource lock; retain per-command revision/receipt/audit/outbox. Verify repeated and existing editor grant.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Actual PG atomic decision PASS10.902s; full existing grant row (editor) unchanged, revoked grant reissued viewer. Schema has no separate download fields; no claim of implementing download policy. Sharing lifecycle PASS47.867s; lint/typecheck and migration checksums PASS; HTTP album PASS12.8s. Preparing explicit commit.

PUSHED 4ce4fd37666c5fc973193113249e359f73e62182; origin/master exact SHA verified. No separate download field exists in grant schema; entire existing row preserved.
<!-- SECTION:NOTES:END -->

