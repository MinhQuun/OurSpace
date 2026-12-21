---
id: OS-JZDZSY
title: Stage06.8.2 — M05 Anniversary occurrence, counter, and responsive UI
status: in-progress
priority: high
labels:
  - stage06
  - M05
  - P0
  - anniversary
  - occurrence
  - desktop
  - mobile
  - authorization
  - timezone
createdAt: '2026-12-21T04:08:39.075Z'
updatedAt: '2026-12-21T04:24:40.427Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D07
  - M05 D08
  - M05 D09
  - M05 CC-09
  - M05 BR-M05-13
  - M05 BR-M05-16
  - M05 BR-M05-17
  - AC-M05-28
  - AC-M05-29
  - AC-M05-30
  - AC-M05-31
  - P0-M05-03
---
# Stage06.8.2 — M05 Anniversary occurrence, counter, and responsive UI

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete the approved CC-09 Anniversary vertical slice after canonical persistence. Build owner-scoped create/list/detail/edit-date UI for desktop and mobile, expose the original date and counter configuration, and calculate yearly occurrence dates without changing the source date. Keep M05 as the single source of Anniversary dates and preserve private M08 linked-content boundaries.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Anniversary create/list/detail and edit-original-date flows use the authenticated M05 API; owner/private isolation and authorized partner visibility are enforced by the resource ACL on the server.
- [ ] #2 Annual occurrence uses the original date unchanged; Feb 29 remains Feb 29 in leap years and follows the saved Feb 28/Mar 1 policy otherwise; anniversary year count uses calendar occurrences.
- [ ] #3 Days elapsed and ordinal day use the stored reference timezone's calendar date, show 0/1 on the source date and next day, and show a non-negative upcoming countdown for future source dates.
- [ ] #4 Desktop and mobile controls provide accessible validation, loading, success, retry and authorization feedback without placeholder dates; edits warn about counter/reminder impacts and never fabricate a source year/date.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read approved CC-09, D07-D09, BR-M05-13..18, AC-M05-28..31 and design constraints. 2. Inspect available M05 UI patterns and the completed Anniversary persistence task. 3. Implement authenticated create/list/detail/edit UI plus deterministic annual occurrence/counter helpers. 4. Add unit, fresh PostgreSQL/API and two-account desktop/mobile E2E coverage for privacy, date stability, Feb 29, timezone boundaries and past/future counts. 5. Run lint/typecheck/full unit/requirements/PostgreSQL/build and authenticated M05 E2E; request independent review if available. 6. Update reports and close only evidenced criteria; commit/push with Stage 06.8.2 metadata and verify exact-source Quality CI.
<!-- SECTION:PLAN:END -->

