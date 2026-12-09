---
id: OS-CES984
title: Stage05.64e — Preview a selected publication from editor history
status: in-review
priority: medium
labels: []
createdAt: '2026-12-09T13:38:29.843Z'
updatedAt: '2026-12-09T13:41:26.105Z'
timeSpent: 157
---
# Stage05.64e — Preview a selected publication from editor history

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB-11 / P0-M01-08. Connect the authorized publication read through the HTTP handler and editor history on desktop and mobile.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner can open a specific historical publication and return to the history list.
- [x] #2 Require an authenticated session and read budget; return the same missing response for denied and unknown snapshots.
- [x] #3 Verify historical content on desktop and mobile with real PostgreSQL and a production build.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add an authenticated budgeted read endpoint, reuse the reader canvas in the history panel, and extend the existing browser regression.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Desktop/mobile PB-11 browser regression passed 2/2 with the production build and a fresh local PostgreSQL database. Anonymous, malformed, forbidden, missing and throttled requests exercised. Unit 227/227, requirements 18/18, lint and typecheck passed.
<!-- SECTION:NOTES:END -->

