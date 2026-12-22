---
id: OS-YGK8X2
title: Stage06.11 — M05 conflict checks with private Busy/Free protection
status: in-review
priority: high
labels:
  - stage06
  - M05
  - P0
  - conflicts
  - busy-free
  - privacy
  - authorization
  - desktop
  - mobile
createdAt: '2026-12-21T04:09:23.685Z'
updatedAt: '2026-12-22T02:22:57.955Z'
timeSpent: 60309
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D17
  - M05 D18
  - M05 CC-12
  - BR-M05-33..37
  - AC-M05-49..52
---
# Stage06.11 — M05 conflict checks with private Busy/Free protection

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement M05 conflict detection and opt-in Busy/Free behavior with privacy-safe results, overlap rules, timezone handling, and explicit user control.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Conflict checks warn but do not block saving by default and show only readable/shared Event details.
- [x] #2 Private Event Busy/Free is OFF by default; when enabled, other users see only permitted free/busy overlap information, without title/count/metadata.
- [x] #3 All-day and overnight overlaps follow approved conflict rules; occurrence/timezone calculations match visible event time semantics.
- [x] #4 Desktop/mobile allow controlling Busy/Free and present accessible conflict warnings; server rechecks privacy and authorization for every query.
- [x] #5 Fresh PostgreSQL and two-account E2E verify allow/deny, default-off privacy, opt-in minimal projection, overlap/DST and revocation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Use half-open UTC ranges for readable conflicts and existing occurrence projections. Bind private Busy/Free opt-in to an active space and specific event, expose a generic warning without details. Exclude cancelled, deleted and informational all-day entries. Support save anyway and cover default denial, opt-in, boundary, DST, overnight, recurrence and revoke on both authenticated browser projects.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
06.11 on 97f209a4 worktree. Migration 0292 and authenticated Playwright desktop + Pixel 7 on fresh ourspace_m05_busy2_1221 passed 8/8. Includes opt-in/off, clipped intervals, overnight DST, recurring occurrence, adjacency, save anyway, grant/revoke and disconnect. Unit suite 315/315, requirements 18/18, lint, typecheck and build passed. Follow up BR-M05-37 in lifecycle and series edits. No independent review yet.
<!-- SECTION:NOTES:END -->

