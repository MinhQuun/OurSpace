# Stage 06 — M05 P0 coverage audit

**Ngày kiểm kê:** 2026-12-21 (Asia/Saigon)
**Approved source:** `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md`, M05 D01–D22, CC-01–CC-17, BR-M05, AC-M05-01–75, and Definition of Done.
**Baseline:** `5938a8b1d9de3469830846608a1842a0669cf6e6` (before Stage06.8.1).
**Implemented checkpoints:** `b582b4d483c310d0a70793c61bd6a4e9931d0046` (Anniversary persistence; pushed) and the current Stage06.8.2 worktree (source commit and exact-source Quality pending).
**Nature of this file:** implementation coverage/task audit, not an independent acceptance review or a formal defect finding.

## Current coverage

| Approved P0 area | Current evidence / status | Knowns tracking |
|---|---|---|
| Month, Week, Day and Agenda views; private event create | Implemented in earlier Stage 06 reports. Week/Day/Agenda tasks remain in review; final-source authenticated E2E and independent acceptance still required. | OS-C5ME17 done; OS-PGDY0J, OS-CTFRJY, OS-96YG6Z in review; OS-D7ANC3 done |
| Event detail, invitations and actor-specific RSVP | Implemented and locally tested in earlier report. `OS-59N85E` AC for permitted participant display names remains open; final desktop/mobile gate is still required. | OS-59N85E in progress |
| Canonical Anniversary source persistence, occurrence/counter and responsive CC-09 UI | Migrations 0287–0288; authenticated create/list/detail/edit; owner/editor write ACL and viewer read ACL; date-only source, annual Feb 29 policy, counter/year math, responsive Month View, optimistic edit, audit/outbox. Local unit, focused PostgreSQL and authenticated desktop/mobile evidence passed; exact-source CI and full PostgreSQL suite are pending. | OS-JCBY15 done; OS-JZDZSY in progress pending exact-source gate |
| Recurring Series and occurrence exceptions | No complete Stage 06 P0 implementation/evidence tracked yet. Needs bounded generation, DST, edit/delete scope and protected exceptions. | OS-C009W7 todo |
| Per-account in-app reminders and quiet hours | No complete Stage 06 P0 implementation/evidence tracked yet. Needs recipient isolation, dedupe, lifecycle/revoke and private-content redaction. | OS-4GVD4C todo |
| Conflict detection and Busy/Free | No complete Stage 06 P0 implementation/evidence tracked yet. Busy/Free defaults OFF; overlap warnings cannot disclose private metadata. | OS-YGK8X2 todo |
| Event edit/cancel/restore/history/Trash and unlink semantics | Existing P0 requires versioned edits, explicit lifecycle scope, safe restore and no cascade deletion across linked modules. Comprehensive evidence not recorded. | OS-W9FQ84 todo |
| Authorized search, structured export, M03 Date Plan and M04 Activity contracts | P0 contracts and privacy-safe export/search are not evidenced as complete. | OS-MJG8JT todo |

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

Stage 06 is **IN_PROGRESS**. At least six follow-on P0 task groups above remain todo; three view tasks remain in review and RSVP has an unchecked profile-name acceptance criterion. Do not mark Stage 06 DONE until all M05 P0 requirements are mapped to current evidence, every task/finding is resolved, and final-source Quality plus authenticated desktop/mobile E2E pass.
