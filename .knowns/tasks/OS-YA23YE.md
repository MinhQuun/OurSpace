---
id: OS-YA23YE
title: Stage06.41 — M05 atomic Add to Calendar for M03 Date Plan and M04 Activity
status: done
priority: high
labels:
  - stage06
  - M05
createdAt: '2026-12-24T07:34:31.796Z'
updatedAt: '2026-12-24T08:21:41.010Z'
completedAt: '2026-12-24T08:21:41.010Z'
timeSpent: 0
---
# Stage06.41 — M05 atomic Add to Calendar for M03 Date Plan and M04 Activity

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
REV-0055. Existing separate Event create and link can leave an orphan on link failure. P0-M05-07, UC-M05-13/14, AC-M05-53–59 and AC-M05-64. Implement in M05 only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A single M05 create command can attach a versioned M03 date_plan or M04 activity to a private Event atomically, with validated date or zoned time. No orphan on invalid, stale, unauthorized or competing link.
- [x] #2 Exact retry returns the same Event, changed input or second command cannot duplicate it, and replay checks live access and link state. No source status write or automatic sharing.
- [x] #3 Prove both modules on fresh PostgreSQL, authenticated desktop/mobile, negative cases, live source schedule, cancel/unlink and independent review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Migration 0325 with one SQL transaction delegating to existing Event and link functions. Optional source input in POST /api/calendar/events, service validation, concurrency and UI/API E2E evidence. Re-run integrated final gate on corrected source.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
06.41 worktree on a0558aeb. AC1–2: 0325 and POST /api/calendar/events with source.resourceId/version use one transaction, live grants and separate command namespace. Two-command contention, concurrent replay, stale version 409, 403 revoke and rollback covered. AC3: capsule_review accepted final changes. PostgreSQL M05 21/21, full DB 138/138, service/HTTP 42/42, authenticated Calendar + reveal 44/44 on fresh ourspace_m05_final_0641_01. Covers both M03/M04 resources from M05, proposal and cancellation, preserving upstream data.
<!-- SECTION:NOTES:END -->

