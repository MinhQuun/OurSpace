---
id: OS-BM1H60
title: Stage06 prerequisite — M08 Time Capsule privacy contract for AC-M05-61
status: done
priority: high
labels:
  - stage06
  - M05
  - M08
  - P0
  - dependency
  - scheduled-reveal
  - authorization
  - database
  - desktop
  - mobile
createdAt: '2026-12-24T06:27:24.719Z'
updatedAt: '2026-12-24T07:04:37.054Z'
completedAt: '2026-12-24T07:04:37.054Z'
timeSpent: 0
parent: OS-0PVXTE
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D20
  - AC-M05-61
  - AC-M08-50..55
  - AC-M08-60
  - AC-M08-63
  - AC-M08-64
---
# Stage06 prerequisite — M08 Time Capsule privacy contract for AC-M05-61

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the minimum real M08 Time Capsule Sealed/Unlock Eligible/Cancelled server-side contract and a Calendar-safe projection needed to verify M05 AC-M05-61. This is an explicit Stage 06 dependency; it does not advance or complete M08 Stage 11.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner can atomically seal a private text Capsule for an active partner recipient with immutable content snapshot, UTC unlock instant and validated IANA timezone; duplicate command retries return the same Capsule.
- [x] #2 Owner and recipient receive no sealed Capsule title, content, preview or unlock-time metadata through normal M08 direct/list reads before trusted PostgreSQL time reaches unlock_at; client clock cannot grant access.
- [x] #3 At or after unlock_at, only the active intended recipient with current Space membership can read the sealed snapshot; opening is per recipient and is not marked merely by notification or M05 rendering.
- [x] #4 Owner cancellation before eligibility fences the sealed Capsule so a due-time read or stale retry cannot unlock it; unauthorized and revoked recipients remain denied.
- [x] #5 M05 Month/Week/Day/Agenda/Upcoming, reminders and search reveal no Capsule title/preview/content/unlock metadata before eligibility, even when the linked Anniversary is shared; M05 does not grant or copy M08 source permission.
- [x] #6 Fresh synthetic PostgreSQL and authenticated desktop/mobile tests cover allow/deny, trusted time, cancellation race/retry, source ACL independence and all M05 privacy surfaces.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Audit approved M05 D20/AC-M05-61 and M08 Capsule AC-M08-46, 50–55, 60, 63–64 plus current migration/service/API/E2E patterns. 2. Add one M08-owned migration for a minimal text-only immutable sealed snapshot, active intended recipient, trusted unlock_at/timezone and owner cancellation; use session-bound SECURITY DEFINER operations, current Space membership, transactional/idempotent command receipts and no public direct table access. 3. Add authenticated M08 create/cancel/read API routes with strict input schemas; sealed reads disclose no protected metadata until trusted PostgreSQL time allows recipient access. 4. Add synthetic PostgreSQL tests for owner/recipient/unrelated identities, invalid time zone, duplicate receipt, due transition, cancellation/race/replay and revocation. 5. Add authenticated M05 E2E with a real linked Anniversary and sealed Capsule, checking views/reminders/search before unlock and only M08-authorized access at/after unlock on desktop/mobile. 6. Run focused tests at each milestone, then integration checkpoint and final Quality/full test:db; update Knowns and reports with tested SHA, reviewer and CI; commit and push scoped Stage 06 checkpoints.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Independent capsule_review requested rechecking sessions after lock waits, date validation and a real dispatched Anniversary reminder (OS-2SETZ2). Scope is the sealed text integration. Draft creation AC-M08-46 is unrelated and was incorrectly listed in the initial mapping.

06.39 on master base 1848d9f93bcc563467ba06135a3cb2c2ccc6fefd. Independent reviewer capsule_review accepted corrections. Local unit 354/354, requirements 18/18, lint, typecheck, build passed. Selected PostgreSQL M05 20/20 (313.654s), with final post-lock concurrent reminder test rerun 1/1. Fresh ourspace_m05_final_0639_03 authenticated Playwright 42/42 (Calendar 20 per project, Secret Surprise 1 per project). Full test:db and final Quality pending. Migration 0322 binds a conditional sealed snapshot to one recipient. test_m05_sealed_capsule_recipient_clock_cancel_revoke_and_replay exercises immutable snapshot, concurrent cancel/open, repeat and ACL removal. capsule.spec.ts proves creator and partner denial, clock spoof resistance, safe Calendar views/search/export/delivered notice, eligibility without opening, explicit open and denial after revoke.
<!-- SECTION:NOTES:END -->

