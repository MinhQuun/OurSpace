---
id: OS-1GMHVK
title: Stage07.01 — M03 Place identity, categories and directions
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:25:05.561Z'
updatedAt: '2026-12-24T09:41:16.637Z'
completedAt: '2026-12-24T09:41:16.637Z'
timeSpent: 678
assignee: codex
---
# Stage07.01 — M03 Place identity, categories and directions

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-01 · AC-M03-01–09,12–13,77. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Create private places for all eight groups, distinct branches, required name/category and optional location. Retry is safe.
- [x] #2 Review safe map suggestions, fallback manually, warn only about visible duplicates. Test directions and missing location on desktop/mobile.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Place identity, categories and directions, exercise AC-M03-01–09,12–13,77, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage 07.02 on 9abb61e6cc8bd9512d7d03742f34868ebca463f1 + directory changes. AC1 all 8 categories from two viewport projects, name/category validation, no GPS, concurrent replay and private branches. AC2 safe link suggestions, direction fallback, duplicate warning and dropped-response retry. 15/15 Vitest, 4/4 PostgreSQL M03+M05, 8/8 Playwright. Reviewer directory_review accepted REV-0056 and REV-0059. See Docs/BuildReports/Stage-07-Food-Places.md.

REV-0060 identified before push. Reopened duplicate warning for simultaneous different titles at one map URL, address or coordinate.

REV-0060 rechecked by directory_review. Per-creator lock, parallel PostgreSQL barrier with different titles and identical maps, addresses or coordinates passed 1/1. Authenticated 8/8 again on fresh database.
<!-- SECTION:NOTES:END -->

