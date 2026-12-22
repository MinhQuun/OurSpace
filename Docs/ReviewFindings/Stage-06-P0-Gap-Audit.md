# Stage 06 — M05 P0 coverage audit

**Ngày kiểm kê:** 2026-12-22 (Asia/Saigon)
**Approved source:** `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md`, M05 D01–D22, CC-01–CC-17, BR-M05, AC-M05-01–75, and Definition of Done.
**Baseline:** `5938a8b1d9de3469830846608a1842a0669cf6e6` (before Stage06.8.1).
**Latest pushed source:** `ff5c2541566138fad24849e08a87f4373d55aeea` (06.16 recovery drill includes two M03/M04 links; exact-source Quality #747 running). **Latest local worktree:** documentation checkpoint only; see Stage report. Re-query Knowns before any task closure.
**Implemented checkpoints:** `600a627c7aefe59870833b8e023c9be12304a656` (Anniversary source/UI; pushed and exact-source Quality #734 passed), pushed recurrence source `f3fc73a08fb252e8dd44d5c2862820265023fcba` (exact-source Quality #735 passed), and scoped edits `8d9fd937beced325777717b22e918704baadb3d4` ([Quality #736](https://github.com/MinhQuun/OurSpace/actions/runs/50767917442) passed).
**Nature of this file:** implementation coverage/task audit, not an independent acceptance review or a formal defect finding.

## Current coverage

| Approved P0 area | Current evidence / status | Knowns tracking |
|---|---|---|
| Month, Week, Day and Agenda views; private event create | Implemented in earlier Stage 06 reports. Week/Day/Agenda tasks remain in review; final-source authenticated E2E and independent acceptance still required. | OS-C5ME17 done; OS-PGDY0J, OS-CTFRJY, OS-96YG6Z in review; OS-D7ANC3 done |
| Event detail, invitations and actor-specific RSVP | Fresh authenticated desktop/mobile E2E proves display-name grant/revoke, per-account RSVP persistence and Event access revocation. Exact-source Quality #735 passed for pushed source `f3fc73a0`. | OS-59N85E done |
| Canonical Anniversary source persistence, occurrence/counter and responsive CC-09 UI | Migrations 0287–0288; authenticated create/list/detail/edit; owner/editor write ACL and viewer read ACL; date-only source, annual Feb 29 policy, counter/year math, responsive Month View, optimistic edit, audit/outbox. Exact-source Quality #734 passed on pushed source `600a627c`; local focused/full PostgreSQL and authenticated desktop/mobile evidence are recorded in the Stage report. | OS-JCBY15 done; OS-JZDZSY done |
| Recurring Series and occurrence exceptions | Pushed migration 0289 provides bounded rule persistence, stable occurrence projection, exceptions, explicit cancellation scopes, ACL and replay checks; exact-source Quality #735 passed. Pushed migration 0290 adds append-only scoped title/description edit overlays for one occurrence, following occurrences and the whole series. Fresh authenticated desktop/mobile E2E passed 2/2, covering projected scopes and preserved edit records. Broader event edit fields, reminder ACL integration and independent review remain open. | OS-C009W7 in-progress |
| Per-account in-app reminders and quiet hours | Migration 0291 (pushed in `97f209a4`, Quality #737 running) and the Notification Center passed local PostgreSQL 1/1 and authenticated reminder E2E 2/2. Grant revocation and generic body protection are covered. Linked-source permissions, restore and exact-source Quality remain open. | OS-4GVD4C in-progress |
| Conflict detection and Busy/Free | Migration 0292 and conflict API/UI implement owner opt-in Busy/Free and private interval projection. Lint, typecheck, build, 315 unit tests, 18 requirements, full PostgreSQL exit 0 and fresh authenticated desktop/mobile E2E 8/8 passed. Exact-source Quality and independent review pending. | OS-YGK8X2 in-review |
| Event edit/cancel/restore/history/Trash and unlink semantics | Versioned owner/editor edits, cancellation/history and owner-only 30-day Trash/restore have focused PostgreSQL and authenticated desktop/mobile evidence. REV-0038 (M10 manual/expired purge transition) was fixed in migration 0300 and independently verified against the PostgreSQL regression. Pushed migration 0301 and authenticated API routes persist reference-only M03/M04 links with current ACL filtering and source-authorized unlink; focused PostgreSQL 1/1 and desktop/mobile E2E 2/2 passed. Exact-source Quality #745 passed on `6555a3a9b92d7162eeab1b4021822ef9bb042ed0`. Source UI/picker, sync/cancel choices, recurrence split mapping, broad multi-role/revoke/race coverage, independent review and remaining task acceptance remain open. | OS-W9FQ84 in-progress |
| Authorized search, structured export, M03 Date Plan and M04 Activity contracts | P0 contracts and privacy-safe export/search are not evidenced as complete. | OS-MJG8JT todo |

Additional exit criteria tracked on 2026-12-21 include isolated recovery (OS-YK2W24), linked-source ACL and scheduled reveal (OS-0PVXTE), and Upcoming plus account timezone and cross-device parity (OS-BZ0BXX).

## Verification for the new persistence slice

- Focused service and HTTP tests: 2 files, 17 passed.
- Full unit suite: 52 files, 298 passed.
- Requirements: 18/18; lint, typecheck, and production build (114 routes) passed.
- Fresh PostgreSQL Anniversary integration: 1/1 passed; full PostgreSQL integration: 119/119 passed, including M01 Book-presence and realtime probes.
- Exact-source GitHub Quality workflow and authenticated M05 desktop/mobile final-source E2E have not run for the Stage06.8.1 checkpoint.
- Changed-file credential-pattern scan reported 0 matches. The whole-history audit was stopped before completion and is not claimed as a pass.
- Known worker was unavailable during this checkpoint. Local review and automated evidence do not count as independent acceptance.

## Stage06.8.2 UI and edit verification (2026-12-21)

- Focused service/HTTP/date tests passed 20/20; full Vitest passed 53 files / 301 tests; requirements 18/18; lint, typecheck and production build passed.
- Fresh PostgreSQL Anniversary integration passed 1/1, including source date edit, idempotent replay, stale-version rejection, owner/outsider ACL, viewer read and editor write. Full repository PostgreSQL regression passed 119/119, including both M01 realtime probes.
- Authenticated M05 desktop/mobile E2E passed 2/2 on a fresh synthetic database, covering create, private denial, explicit viewer share, authorized detail and optimistic source-date edit. The E2E database was dropped after the run.
- No independent reviewer is available; this remains an implementation coverage audit, not formal acceptance. Recurrence, reminders, conflict/Busy-Free, lifecycle/history/unlink, search/export and M03/M04 remain open.

## Stage 06 exit status

## Stage06.9 recurrence cancellation-scope E2E refresh (2026-12-21)

- The first scope-only run passed on synthetic `ourspace_m05_scope2`, then the expanded matrix reproduced missing future occurrences when a series root predates the visible range. The service query was fixed to load the full ACL-filtered canonical Event projection and a unit regression was added.
- A fresh migrated/seeded synthetic database `ourspace_m05_scope8` then passed Calendar E2E on desktop Chromium and Pixel 7 mobile (2/2), covering weekly recurrence, monthly day-31 fallback, leap-year fallback, New York DST gap/fold, replay, all cancellation scopes and view counts. The test asserted persisted whole-series cancelled status. The synthetic database was dropped after the run.
- Latest local checks after the service fix: full Vitest 54 files / 314 tests; requirements 18/18; lint; typecheck; build 114 routes; full PostgreSQL 120/120 and both M01 realtime probes; recurrence-focused Vitest 31/31; authenticated E2E 2/2. This checkpoint does not close recurrence. Edit scopes and revoke E2E remain open; there is no exact-source Quality result for the worktree. No independent acceptance or task closure is claimed.

## Stage 06 exit status

Stage 06 is **IN_PROGRESS**. RSVP is done; three M05 tasks remain in review, recurrence and reminders are in progress, and six tasks are todo. Broader recurrence editing, reminders, conflict/Busy-Free, Event lifecycle/history/unlink, search/export/integration and independent view review remain open. Do not mark Stage 06 DONE until all M05 P0 requirements are mapped to current evidence, every task/finding is resolved, and final-source Quality plus authenticated desktop/mobile E2E pass.
