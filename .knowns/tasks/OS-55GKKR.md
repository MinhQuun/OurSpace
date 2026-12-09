---
id: OS-55GKKR
title: Stage05.58 — add atomic per-object Photobook edit leases
status: in-review
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - collaboration
  - object-lease
  - authorization
  - database
createdAt: '2026-12-09T02:31:31.558Z'
updatedAt: '2026-12-09T02:44:43.522Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.3
  - M01 §8.4
---
# Stage05.58 — add atomic per-object Photobook edit leases

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add the PostgreSQL authority primitive for exclusive drag/resize sessions on one Photobook element. Leases must be atomic per Page/element, short-lived, bound to an authenticated account session and an opaque per-tab token whose hash alone is stored, and current Book/Page authorization must be rechecked for every operation. This is a backend slice; do not claim the user-visible M01 coordination complete until the API and editor are wired in follow-up tasks.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Concurrent lease acquisition for the same authorized Page/element succeeds for at most one opaque tab token; a different element can be leased independently.
- [x] #2 Acquire, renew, and release recheck current authenticated edit access and Page privacy; expired or revoked sessions cannot retain or renew a lease.
- [x] #3 Lease tokens are not persisted or exposed by database reads; runtime roles cannot directly read or mutate lease rows.
- [x] #4 Fresh PostgreSQL integration verifies contention winner, denial to the competing session/token, independent-element leases, release, expiry recovery, and revoked/unshared access.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read current M01 lock/session schema patterns and migration/test conventions; identify session and Page ACL source of truth. 2. Add migration 0231 with a private lease table plus SECURITY DEFINER acquire/renew/release functions, atomic per-object serialization, bounded lease duration, token hashing, and least-privilege grants. 3. Add fresh-PostgreSQL integration coverage for contention, different-object independence, expiry, release, and authorization revocation. 4. Run targeted DB integration, lint, typecheck, relevant unit tests and build as appropriate; inspect migration checksum, diff and secrets. 5. Commit/push with required Conventional Commit + Stage/Related body, verify remote SHA, update Build Report and re-read the full current Review Findings. Keep UI/API integration and end-to-end coordination explicitly open as follow-up.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Added additive migration 0231 with a private per-Page/element lease table and SECURITY DEFINER acquire/renew/release functions. A fixed 15-second expiry, per-object transaction advisory serialization, hashed opaque tab tokens, current collaboration ACL checks, expired-row cleanup, and runtime least-privilege grants are implemented. Fresh randomized PostgreSQL integration passed 1/1 with two concurrent psql sessions: one contender wins, competing same-tab/different-tab tokens lose, independent objects proceed, release and expiry permit another lease, expired and revoked sessions cannot renew, private Page ACL is enforced, an explicitly granted Editor can acquire, an unrelated account is denied, and runtime has no direct table privileges or raw-token rows. Lint, typecheck, unit tests (44 files/218 tests), requirements (18/18), build (108 routes), and Python compile passed. This is the DB authority slice only; the HTTP API and editor interaction remain follow-up work.

Commit `9e5fa9c1cfc565d900f61c7119a78b8e117e1663` (`feat(m01): add atomic element edit leases`) was pushed to origin/master and `git ls-remote` matched the full SHA. GitHub Actions Quality gates run #680 (`48215421362`) is pending. The task is in review; lease API/fencing and editor wiring remain separate follow-up work.
<!-- SECTION:NOTES:END -->

