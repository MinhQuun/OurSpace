---
id: OS-W9TM7P
title: Stage08.01 — M04 Trip lifecycle, Home, Library, Search, Duplicate and Roles
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:39.073Z'
updatedAt: '2026-12-25T14:57:56.529Z'
completedAt: '2026-12-25T14:57:56.529Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-01,AC-M04-02,AC-M04-03,AC-M04-04,AC-M04-05,AC-M04-07,AC-M04-08,AC-M04-09,AC-M04-10,AC-M04-56,AC-M04-57,AC-M04-58,AC-M04-59,AC-M04-69,AC-M04-70
---
# Stage08.01 — M04 Trip lifecycle, Home, Library, Search, Duplicate and Roles

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-01, P0-M04-06. D01-D04. AC-M04-01..05,07..10,56..59,69..70. TP-01..04,16,18.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Support Dreaming (no dates), Tentative period, Quick/Full/Day/Multi-destination/International trips, search/filter, duplicate reset, cancel/reopen, archive without auto Completed.
- [x] #2 Default Private with explicit Owner/Editor/Commenter/Viewer roles enforced server-side across read/write/search; backward compatible with 0336 trips table.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
08.01 verified locally: migration 0341 preserves 0336 backward compat (test_m03_trip_and_expense_references OK). test_m04_trip_lifecycle_privacy_duplicate_and_reschedule PASS. ESLint 0 warnings, typecheck OK, Vitest 7/7, build 133 routes, Playwright trips-lifecycle.spec.ts desktop/mobile 2/2 on fresh synthetic ourspace_m04_e2e_0801.
<!-- SECTION:NOTES:END -->

