---
id: OS-YGK8X2
title: Stage06.11 — M05 conflict checks with private Busy/Free protection
status: done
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
updatedAt: '2026-12-22T13:24:47.443Z'
completedAt: '2026-12-22T13:24:47.443Z'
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
Use the same bounded wall-clock projection for preview and calendar reads. Check creation, timing edits and moved occurrences against authorized Event intervals and explicit Busy/Free. Exclude only the original identity on moves. Cover DST, boundary contact, private denial and explicit save anyway on both layouts.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
06.11 on 97f209a4 worktree. Migration 0292 and authenticated Playwright desktop + Pixel 7 on fresh ourspace_m05_busy2_1221 passed 8/8. Includes opt-in/off, clipped intervals, overnight DST, recurring occurrence, adjacency, save anyway, grant/revoke and disconnect. Unit suite 315/315, requirements 18/18, lint, typecheck and build passed. Follow up BR-M05-37 in lifecycle and series edits. No independent review yet.

2026-12-22 • Independent review of fc03b5af found REV-0042. Reopening AC1 and AC3 for conflicts on subsequent occurrences and timing edits. Recheck with authenticated tests and independent review before closure.

06.11.1 • Independent reviewer review_m05_views accepted 5/5 after the self-overlap fix. Local build, lint, typecheck, 324 unit tests and 18 requirements passed. Fresh synthetic ourspace_m05_search_0be0351d987c passed all 12 authenticated M05 Playwright cases (6 desktop, 6 Pixel 7), including subsequent weekly collision, two adjacent vs overlapping intervals within a draft, owner and partner ACL, Busy/Free opt-in and revoke, occurrence move with same-series collision, timing edit and explicit save anyway. Preview uses up to 12 candidates through the end of year +12.
<!-- SECTION:NOTES:END -->

