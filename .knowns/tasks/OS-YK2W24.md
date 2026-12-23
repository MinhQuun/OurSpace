---
id: OS-YK2W24
title: Stage06.14 — M05 recovery and reminder replay protection
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
createdAt: '2026-12-21T09:32:29.935Z'
updatedAt: '2026-12-22T13:30:19.738Z'
completedAt: '2026-12-22T13:30:19.738Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 §23.1
  - AC-M05-71
  - AC-M05-75
---
# Stage06.14 — M05 recovery and reminder replay protection

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Exercise a real backup and restore of synthetic M05 data in an isolated local database. Include recurring exceptions, invitations, reminders, links, Trash, revoked access and current permissions.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Restore the synthetic backup into a new database and verify canonical identities, edits, exceptions, links, grants, invitations and Trash records.
- [x] #2 Prove stale or processed reminders do not replay and revoked users cannot see restored data. Record evidence and clean up isolated fixtures.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inventory the calendar tables and restore dependencies. Build an isolated backup fixture and restore it into a separate synthetic database. Exercise current ACL, linked references and reminder idempotence before cleaning up both databases.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
M05 synthetic recovery drill implemented in `scripts/m05_recovery_drill.mjs` and wired as `npm run test:m05:recovery` plus a Quality workflow step. Local run passed: pg_dump of a newly migrated/provisioned synthetic M05 database, pg_restore into a new isolated database, exact table/row-hash comparison across 85 tables, edited Event/version, recurrence series/exception, invitation, active and revoked grants, Trash item/recovery row, processed reminder state, post-restore `process_due_calendar_reminders=0`, partner allow for active grant, and deny for revoked/unrelated accounts. Both generated databases were marker-checked and removed by the drill. AC 2 is checked. AC 1 remains open because M05 source-link schema is not implemented, so linked source restoration cannot yet be proved. Exact-source Quality is pending for this code change.



Code milestone source commit `865f2198a9e06e055082ae15a8fb2b1e17a33f8b` adds the isolated M05 pg_dump/pg_restore recovery drill and wires it into the Quality workflow. The commit is local on master and awaits its report checkpoint and fast-forward push. Local recovery, lint, typecheck, unit and requirements gates passed; exact-source Quality remains pending. AC 1 remains open because the source-link table/API does not exist; AC 2 is checked.



Evidence audit correction: AC 2 remains unchecked until stale scheduled reminders are also explicitly covered. The current recovery drill proves processed reminders do not replay and revoked/unrelated users cannot read restored Events; upcoming code will add an explicit stale-after-reschedule case before re-checking AC 2.



Follow-up evidence audit and expanded recovery drill: the first version proved processed reminders do not replay but did not explicitly test stale scheduled work, so AC 2 was temporarily unchecked. The updated drill now also creates a due-today reminder, reschedules its Event to a future date, verifies the reminder remains scheduled and `process_due_calendar_reminders` returns 0, then verifies post-restore processing still returns 0 and notification count is unchanged. The updated synthetic recovery run passed. Code commit (still local/unpushed): `4a615d01d38a0492738857e8e50e031bb1fa1ee7`. AC 2 is checked again; AC 1 remains open only for linked-source restoration.



Exact-source Quality confirmation: manual Quality #744 completed successfully with all 40 workflow steps passing on pushed `master` SHA `1bdcb14e6326974c7462d18f94dddd9894a4f898`, including the newly wired isolated M05 recovery step, full DB integration, Calendar desktop/mobile E2E, runtime and auth suites: https://github.com/MinhQuun/OurSpace/actions/runs/51007776674. AC 2 remains checked. AC 1 remains open only for M03/M04 linked-source persistence/restore coverage.





M05 linked-source recovery extension 2026-12-22: `scripts/m05_recovery_drill.mjs` now creates synthetic M03 Date Plan and M04 Activity resources plus two source links to a shared Event. A fresh marker-protected dump/restore compared 86 application tables and canonical row hashes; restored link IDs/modules/resource kinds matched, the Event owner read both links, and an Event-only partner saw neither private source reference. `node --check`, `npm run test:m05:recovery`, and `npm run lint` passed. Commit ff5c2541566138fad24849e08a87f4373d55aeea is on origin/master; manual exact-source Quality #747 is pending on that SHA. AC 1 is not checked pending green exact-source Quality and recorded checkpoint.

2026-12-22 • Independent reviewer review_m05_views accepted both recovery ACs. Quality #747 was cancelled in queue. On fc03b5af68e6fd519e66515583292d18f21f8334 containing the drill, #748 passed recovery but initially timed out in Photobook. Full attempt 2 succeeded (40 steps) on the same SHA including recovery and authenticated Calendar. https://github.com/MinhQuun/OurSpace/actions/runs/51029436256/job/157665062306
<!-- SECTION:NOTES:END -->

