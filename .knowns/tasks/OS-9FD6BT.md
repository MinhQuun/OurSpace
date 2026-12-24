---
id: OS-9FD6BT
title: Stage11 — M08 Secret Surprise reveal contract for M05 Calendar
status: done
priority: high
labels:
  - stage11
  - M08
  - P0
  - scheduled-reveal
  - authorization
  - calendar
createdAt: '2026-12-24T04:34:31.116Z'
updatedAt: '2026-12-24T05:06:45.312Z'
completedAt: '2026-12-24T05:06:45.312Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M08_SPECIAL_MOMENTS_BRD_V1.0.md
fulfills:
  - AC-M08-31
  - AC-M08-34
  - AC-M08-37
  - AC-M08-41
  - AC-M08-42
  - AC-M08-43
  - UC-M08-10
  - UC-M08-11
  - AC-M05-60
---
# Stage11 — M08 Secret Surprise reveal contract for M05 Calendar

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the approved M08 Secret Surprise lifecycle and current-authorization projection needed by M05 linked Special Moment/Anniversary views. Keep the slice limited to Secret/Teaser reveal privacy; do not implement unrelated M08 Moments, Letters or Time Capsules.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A Surprise is Private + Secret by default; the creator can schedule an explicit reveal time and recipient without sharing or changing the ACL of any linked M05 Anniversary or other source.
- [x] #2 Before reveal, the recipient cannot infer Secret Surprise existence or protected time/content through list, count, search, direct URL, M05 Month/Week/Day/Agenda/Upcoming, reminders, or stale/replayed requests. Teaser data is available only when explicitly configured and contains only approved fields.
- [x] #3 A trusted server-side scheduled action reveals only when due and currently authorized; exact retries are idempotent, and cancellation or permission revocation fences pending actions and stale retries.
- [x] #4 After reveal the correct recipient may access the authorized projection, but Revealed never marks content Opened; current source ACL revocation removes access from M05 and M08 reads.
- [x] #5 Fresh synthetic PostgreSQL tests cover owner/recipient/unrelated account allow-deny, pre-reveal, due transition, cancellation, revoke and replay; authenticated desktop and mobile E2E prove no leak through a shared M05 Anniversary before reveal and correct projection after reveal/revoke.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read approved M08 Surprise state, BR, UC, AC, security and M05 link contracts; map exact data owners and time semantics. 2. Inspect Next.js 16 route-handler docs, M05 service/migration/API patterns, test harness and Quality workflow. 3. Add the smallest M08 domain schema/service/API for Secret Surprise create, schedule, reveal/cancel and live recipient ACL projection; make M05 call the M08 owner contract and never copy source permissions. 4. Add PostgreSQL authorization/replay/time tests and authenticated desktop/mobile E2E for shared Anniversary privacy before reveal, after reveal and after revoke. 5. Run focused PostgreSQL and M08/M05 E2E, then focused lint/type/unit/build; request independent security review. 6. Update Stage 11 dependency task plus Stage 06/M05 Knowns and reports with source SHA/test evidence; commit and push each milestone. Return to Stage 06 and rerun all required exact-source gates before closing OS-0PVXTE.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
User explicitly resumed the blocked Stage 06 goal and authorized implementing the M08 Stage 11 prerequisite before returning to Stage 06. The M08 BRD exists in Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M08_SPECIAL_MOMENTS_BRD_V1.0.md but says code is not yet implemented. Existing repo has no M08 source/module/migrations/tests. Keep this task to the Secret Surprise reveal contract needed by M05; do not imply full M08 Stage 11 completion.

Implemented and verified as a limited M08 prerequisite, not full Stage 11. M08 resource is private by default with Secret default; explicit Teaser returns only teaser text. Reveal uses PostgreSQL statement_timestamp, row lock and one-time grant; cancel/reveal race is fenced; retry is idempotent; audit receipts contain no secret payload; reveal never marks Opened. Optional M05 Anniversary reference does not change source ACL and returns date only while current viewer can read the source. Evidence on working tree based on 82f3406b71997da834d0e43b63b7392b3227cd58: python scripts/m08_reveal_integration.py passed 2/2 on fresh disposable DBs; authenticated playwright.media.config.ts special-moments/reveal.spec.ts passed desktop+mobile 2/2 on a clean DB; npm run typecheck, targeted eslint and npm run build passed. E2E checks M05 Month/Week/Day/Agenda/Upcoming/Search, pre-reveal hidden, post-reveal allowed, source ACL revoke and content grant revoke. Full M08 Home/Feed/Counter/M02/M06/M07/Time Capsule functionality is not claimed.
<!-- SECTION:NOTES:END -->

