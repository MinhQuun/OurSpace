---
id: OS-JJR7JW
title: Stage05.69a — add secure Photobook presence tickets and projection
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - presence
  - database
  - authorization
  - m10
createdAt: '2026-12-10T05:23:59.096Z'
updatedAt: '2026-12-10T05:46:26.908Z'
completedAt: '2026-12-10T05:46:26.908Z'
timeSpent: 0
parent: OS-860E0F
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.1
  - M01 §8.3
  - AC-23
  - AC-24
  - AC-36
---
# Stage05.69a — add secure Photobook presence tickets and projection

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Build the database boundary for the forthcoming realtime Book presence stream. Store only short-lived hashed authentication tickets, issue them to active authenticated sessions with current Book read access, resolve/recheck them on connection, and provide a viewer-specific safe profile/Page projection. Page labels are returned only when the recipient can currently read that Page; display names are disclosed only through current M10 profile-field permissions. Presence itself remains in memory and is never persisted.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An additive migration provides hashed, expiring session-bound Book presence tickets with explicit runtime-only grants; issue/resolve checks authentication, account state, active Book, and current Book read ACL.
- [x] #2 A viewer-specific projection returns a collaborator's display name only if their M10 display_name grant is active for that viewer; otherwise it returns no personal identifier. It includes current Page title/order only when the viewer can currently read that Page.
- [x] #3 Fresh randomized PostgreSQL tests cover authorized issue/resolve, anonymous/inactive/foreign/revoked Book denial, profile grant/revocation, Page-level privacy filtering, expiration, and runtime grant boundaries.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read the existing M01 collaboration ticket and M10 profile/read-permission SQL and inspect integration test conventions. 2. Add one additive migration for short-lived presence tickets plus issue, resolve, and viewer-specific projection functions; revoke PUBLIC and grant only the runtime where appropriate. 3. Extend fresh randomized PostgreSQL tests for authentication, Book/Page ACL, M10 profile-field grants, expiration and runtime grants. 4. Run targeted DB integration plus lint/typecheck; inspect diff/secrets; update Stage05 Build Report, commit Stage/Related and push master.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented and verified in source commit 6e2289960e4d3b8423d9a2db1412018c9f3b2b1a; Build Report appended and pushed in 8b2d9b5f15cf338f0892f0323636d84703ff9d41. Targeted randomized PostgreSQL integration passed; lint/typecheck/requirements/Python compilation passed. All child acceptance criteria are met; parent realtime/API work remains open.

Report commit 8b2d9b5f15cf338f0892f0323636d84703ff9d41 was pushed and verified on origin/master.
<!-- SECTION:NOTES:END -->

