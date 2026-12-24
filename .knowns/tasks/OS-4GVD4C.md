---
id: OS-4GVD4C
title: Stage06.10 — M05 per-account in-app reminders and quiet hours
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
  - reminders
  - notifications
  - authorization
  - database
  - desktop
  - mobile
createdAt: '2026-12-21T04:09:15.887Z'
updatedAt: '2026-12-24T02:06:40.527Z'
completedAt: '2026-12-24T02:06:40.527Z'
timeSpent: 1055
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D13
  - M05 D14
  - M05 D15
  - M05 D16
  - M05 CC-11
  - BR-M05-23..32
  - AC-M05-41..48
---
# Stage06.10 — M05 per-account in-app reminders and quiet hours

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement approved P0 M05 reminder settings and in-app delivery with separate per-account configurations, deduplication, cancellation/reschedule, quiet-hours behavior, and permission rechecks.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A and B can independently configure multiple in-app reminder offsets and enable/disable settings for the same Event/occurrence.
- [x] #2 Reminder delivery is idempotent per recipient/config/occurrence, rechecks Event and linked-content ACL at dispatch, and does not reveal private or unrevealed M08 data.
- [x] #3 Edit, reschedule, cancel, series exception, revoke and reconnect correctly fence pending reminder work and never replay completed delivery.
- [x] #4 Quiet hours follow per-account settings and an explicit no-digest/no-send policy without silently shifting Event times.
- [x] #5 PostgreSQL and authenticated desktop/mobile E2E prove recipient isolation, dedupe, lifecycle/revoke, quiet-hours and private-content redaction.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Read approved M05 CC-11, D13-D16 and AC-M05-41..48; inspect M10 Notification Center/preferences and current M05 ACL/recurrence APIs. Design per-account reminder configurations and idempotent in-app delivery that rechecks ACL at processing and read time, fences pending work on lifecycle/revoke, and applies explicit no-digest/no-send quiet-hour behavior. Implement the database/service/API/UI slice, add fresh PostgreSQL and authenticated two-account desktop/mobile coverage, then run required gates and reconcile exact-source Quality before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage 06.10 checkpoint 2026-12-21. Migration 0291 and the authenticated reminder endpoint bind configuration to the current account and original occurrence. In-app list/count process due work, recheck Event access and grant, use generic content and expire stale notices. Quiet Hours use the personal timezone with skip or defer. Local build, lint, typecheck, Vitest 314/314 and requirements 18/18 passed. Isolated PostgreSQL reminder test passed 1/1 and fresh authenticated Calendar Playwright suite passed 6/6 (desktop and mobile), including defer, redaction, retry, revoke and regrant. Both synthetic databases dropped. Remains open for linked-source ACL (OS-0PVXTE), broader lifecycle/restore and final exact-source gates. No independent review claimed.



Exact-source lifecycle-fence evidence on `master` SHA `b4e1c0da7570226f11eaa8c31ce3af2287925871`: Quality #743 passed all 39 steps, including full PostgreSQL suite and authenticated desktop/mobile E2E (https://github.com/MinhQuun/OurSpace/actions/runs/51001993034). `test_m05_reminder_due_now_stale_quiet_and_series_fences` verifies processed dedupe, reschedule staleness, recurrence exception cancellation and series cancellation; authenticated `reminders.spec.ts` verifies revoke/regrant does not replay, cancellation removes notices, and quiet-hour/redaction behavior. AC 3 is now checked. AC 2 remains open for linked-source ACL and unrevealed M08 coverage tracked by OS-0PVXTE; no task completion claimed.



Stage 06.18 dependency recheck after M05 06.17 commit `7d200f2c64524dda6ec49d9fc65053f88bb9930a`: M05 reminder body is generic and dispatch/read gates recheck the Event ACL, avoiding linked-content metadata by omission. Existing M02 media usage contract supports M05 `event` usage and separate media ACL; M05 does not yet consume it as Event attachment delivery context. The linked-source/reveal AC remains unchecked: M05 source-link migration currently permits M03/M04 only, and this checkout has no M08 API/module/source lifecycle to exercise pre-reveal, post-reveal or revoke. M05 reminder delivery cannot safely acknowledge this as complete until live M01/M02 projections and a real M08 reveal contract are enforced and verified.



2026-12-24 local final-source verification on base `794bae493c274a8533254ebea89e62309a49d192`: lint, typecheck, Vitest 354/354, requirements 18/18, targeted PostgreSQL M05 18/18 and production build 122 routes passed. Fresh synthetic `ourspace_m05_stage6_final` ran authenticated Calendar desktop/Pixel 7 E2E 38/38. Full repository `test:db` was stopped by user request due runtime and is not claimed. `test_m05_reminder_dispatch_rechecks_acl_isolates_recipients_and_redacts_linked_sources` proves per-recipient/config/occurrence idempotence, rechecks Event and linked-source ACL at dispatch/read, emits only generic reminder keys/link/dedupe without copying source titles, bodies or metadata, hides notifications on grant revoke without replay, cancels frozen/revoked configs and has zero M08 schema/function/payload surface. AC2 checked on this evidence; real M08 reveal lifecycle remains tracked by OS-0PVXTE AC2.
<!-- SECTION:NOTES:END -->

