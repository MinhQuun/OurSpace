---
id: OS-SDMC8Z
title: Stage06.43 — Resolve Calendar and Secret Surprise review REV-0061–0068
status: done
priority: high
labels:
  - stage06
  - M05
  - M08
  - review-fix
createdAt: '2026-12-24T09:48:59.597Z'
updatedAt: '2026-12-24T13:17:29.288Z'
completedAt: '2026-12-24T13:17:29.288Z'
timeSpent: 0
---
# Stage06.43 — Resolve Calendar and Secret Surprise review REV-0061–0068

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Follow up on the eight open findings in Docs/04_OURSPACE_REVIEW_FINDINGS.md after 06.42.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Fence Secret Surprise registration and run the database and browser suites in Quality (REV-0061/0065).
- [x] #2 Reconcile reminders when moving events and validate source links against effective occurrences atomically (REV-0062/0066).
- [x] #3 Filter anniversaries by personal reminders and make create retries idempotent (REV-0063/0064).
- [x] #4 Allow explicit Month navigation and map preferences errors correctly (REV-0067/0068).
- [x] #5 Record verified regression outcomes and update the findings index and history.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Correct explicit Month navigation, preferences mapping, Anniversary retry and search/export. 2. Add forward migrations for shared-write fencing, reminder collisions and effective recurrence checks. 3. Cover regressions in PostgreSQL, unit and browser suites and run both Secret Surprise suites in Quality. 4. Validate and sync reports.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented REV-0061–0070 including added coordinate and four-offset findings. 375 Vitest, typecheck, lint, build passed. PostgreSQL 24 M05/M03 + 3 M08 and 4 focused checks passed. Playwright 42 plus 2 rerun search cases passed. Local evidence and independent review queue in Docs/ReviewFindings/History/2026-12-24.md.
<!-- SECTION:NOTES:END -->

