---
id: OS-YGK8X2
title: Stage06.11 — M05 conflict checks with private Busy/Free protection
status: todo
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
updatedAt: '2026-12-21T04:09:23.685Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D17
  - M05 D18
  - M05 CC-12
  - M05 BR-M05-32..37
  - AC-M05-47..52
---
# Stage06.11 — M05 conflict checks with private Busy/Free protection

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement M05 conflict detection and opt-in Busy/Free behavior with privacy-safe results, overlap rules, timezone handling, and explicit user control.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Conflict checks warn but do not block saving by default and show only readable/shared Event details.
- [ ] #2 Private Event Busy/Free is OFF by default; when enabled, other users see only permitted free/busy overlap information, without title/count/metadata.
- [ ] #3 All-day and overnight overlaps follow approved conflict rules; occurrence/timezone calculations match visible event time semantics.
- [ ] #4 Desktop/mobile allow controlling Busy/Free and present accessible conflict warnings; server rechecks privacy and authorization for every query.
- [ ] #5 Fresh PostgreSQL and two-account E2E verify allow/deny, default-off privacy, opt-in minimal projection, overlap/DST and revocation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Read approved CC-12, D17-D18 and AC-M05-47..52. Inspect existing overlap helpers and permissions. Implement ACL-filtered conflict projections and opt-in availability setting; add negative privacy tests and responsive UI; run full gates and report exact evidence.
<!-- SECTION:PLAN:END -->

