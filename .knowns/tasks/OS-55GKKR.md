---
id: OS-55GKKR
title: Stage05.58 — add atomic per-object Photobook edit leases
status: done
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
updatedAt: '2026-12-11T09:21:31.646Z'
completedAt: '2026-12-11T09:21:31.646Z'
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

2026-12-11 acceptance review found an untested expiry-under-contention failure on committed 891601d. In isolated synthetic ourspace_stage05_commit891601d_20261211: hold the object's advisory lock, start acquire while its session is valid, set that session to expire one second later, then release the lock. Verified result: expired_session=t; acquire_after_lock_wait=t; live_leases=1. The fixed statement_timestamp boundary lets post-lock session checks accept a session that expired during the wait. AC2 is reopened. Plan: add an additive M01 migration after the preserved local 0254 M05 slot, use current wall-clock expiry checks in acquire/renew/release, add contention expiry regression for all three operations, rerun targeted/final gates. A direct synthetic check confirmed sticker/shape renewal currently succeeds, so no element-type regression is inferred from the historical 0231 source.

2026-12-11 regression confirmation: the new test failed all three acquire/renew/release subcases on the unmodified migration tree (1 test, 3 failures, 39.309 s). Added 0255_m01_element_lease_wall_clock_expiry.sql, preserving current function bodies/ACLs/recovery/type predicates while replacing the two checked session-expiry predicates per function with clock_timestamp(). Focused new contention test plus existing comprehensive authorization/exclusivity test passed 2/2 in 70.154 s. Full verification of the final M01 patch is now being run in the isolated checkout without uncommitted M05 migration 0254. AC2 is not rechecked and task is not done until this final evidence is complete.

Individual acceptance completed. The isolated 0255 full suite finished 102/102 in 1103.876s, with realtime/presence POCs also passed. After the intervening schema rename, the exact current lease expiry contention and comprehensive exclusivity/authorization tests passed again 2/2 in 66.078s. AC2 is now proven for acquire, renew and release after real advisory-lock waits: expired sessions reject without row changes. AC1/3/4 were rechecked through the comprehensive lease test covering contention, token/session scope, runtime table denial, revocation, expiry recovery and independent objects. Fix migration a9bf23c is pushed; regression source is committed at 2b39a3f. Full final-source 104-test run and CI #687 remain separate Stage exit evidence, and REV-0035 remains FIXED_PENDING_REVIEW.
<!-- SECTION:NOTES:END -->

