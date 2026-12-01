---
id: OS-1X2CWB
title: Stage04 - Gallery list HTTP pagination
status: done
priority: medium
labels: []
createdAt: '2026-11-26T10:26:09.001Z'
updatedAt: '2026-11-26T10:28:02.719Z'
completedAt: '2026-11-26T10:28:02.719Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Gallery list HTTP pagination

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authenticated gallery API validates bounded cursor and duplicate query/cookies, returns safe50-item pages with live source ACL and no-store.
- [x] #2 Real Next tests prove private isolation, cursor traversal, malformed inputs and revoked session denial.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Wire media.page with opaque timestamp/UUID cursor; enable dedicated media_list budget and minimal execute grant; expand real HTTP test.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Local migration/provisioning/lint/typecheck/build PASS. Next HTTP1/1 PASS7.0s:58 records50+8, private isolation, safe fields, invalid cursor/cookies, revoked session. Commiteb7750be6da6211c21824d06ddef021271dfc7c1 pushed; remote master verified. Next gallery UI/authorized previews.
<!-- SECTION:NOTES:END -->

