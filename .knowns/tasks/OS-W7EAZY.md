---
id: OS-W7EAZY
title: Stage05.77 — prove M01 backup and restore acceptance
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - backup
  - restore
  - acceptance
createdAt: '2026-12-11T09:24:49.185Z'
updatedAt: '2026-12-12T14:28:06.539Z'
completedAt: '2026-12-12T14:28:06.539Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 AC-70
---
# Stage05.77 — prove M01 backup and restore acceptance

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 AC-70 requires restoring Book/Page/asset/permission data into a state that authorized users can read and edit. The current Stage05 evidence covers publication/Trash restore, while Stage03 explicitly leaves full backup/restore unavailable. Audit the approved backup scope and provide a real synthetic backup/restore drill through the supported mechanism, implementing any required M01 integration. Do not count creation of queued backup jobs or publication restore as proof of backup restoration.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Document the approved M01 backup scope and trace the supported backup/restore entry points for Books, Pages, assets and permission state.
- [x] #2 A real synthetic backup restored into an isolated target preserves confirmed content, asset bytes/references and authorization, and permits an authorized edit while denying an unrelated account.
- [x] #3 Record exact source SHA, backup/restore commands and verified outcomes, including any unavailable part, in the Stage05 report without treating queued jobs or publication restore as a completed backup.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Implement a protected local operator recovery drill for AC-70: create a new explicitly marked synthetic database, seed actual M01 Book/Page/text/sticker/image and permission dependencies with real private Storage bytes, capture a consistent PostgreSQL snapshot plus all registered binary bytes in an integrity-checked encrypted artifact, restore into a distinct empty database, and verify source IDs/content/ACL and authenticated desktop/mobile read/edit/deny through existing application paths. Refuse existing restore targets and corrupt artifacts; test replay refusal and revoked/expired access. Do not expose backup to a Partner, run workers or publish restored state automatically. Keep the broader production operator workflow and undeclared retention/RPO policy outside claims, while proving actual M01 recovery rather than queued jobs/publication restore. Add repeatable commands and exact source evidence, obtain independent review and final gates.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Source audit confirms M01 §12.4 explicitly requires one recovery scenario with Pages, sticker, text, image and permissions. M10 §13.2 describes protected system recovery, distinct from a Partner-readable export. Current BackupService delegates to create_backup_job/create_restore_job, which OS-2KMYPH deliberately leaves unavailable pending real artifact execution. The drill must cover actual database plus asset bytes and authenticated read/edit after restore, so metadata jobs or a pg_dump without assets cannot close AC-70. Plan next: inspect current local Storage and database test helpers, implement an isolated protected system-backup drill for the M01 fixture and document its scope. Broader user-facing backup service completeness remains a separately evidenced requirement.

Approved scope traced: M01 §12.4/AC-70 requires a restored Book with Page, sticker, text, image and permissions, readable/editable within its commitment. M10 §§13.2–13.3 and UC-M10-21 define protected operator-controlled system recovery with manifest integrity, dependencies, identity and ACL checks; backup is distinct from partner-readable export. BackupService.createBackup/createRestore invoke SQL functions overridden by migration 0079 to reject unimplemented jobs, as OS-2KMYPH confirms. No working supported backup artifact/restore engine was found in source. A local synthetic protected DB-and-assets drill can establish limited recovery evidence, while it cannot alone prove the broader operator workflow, retention, encryption or platform restore contract. AC2/3 remain open.

2026-12-12 implementation checkpoint: protected synthetic drill now actually captures a consistent pg_dump snapshot plus all registered original/variant bytes, encrypts/authenticates its manifest, rejects corruption before target creation, destroys only its own generated source database/assets, restores a distinct target and compares every row fingerprint across71tables and257migration records. First complete browser run passed2/2 (desktop1.8s/mobile1.3s), exercising both owners per device with real image byte hashes, persisted edits and revoked/expired denial;8assetbytes restored. Source was uncommitted at base084e444; result records exact implementation file hashes. Independent review requested explicit DB-URL override exclusion and manifest↔binary registry completeness; both implemented with negative integrity tests. Ordinary M01 discovery verified unchanged24tests/3files (22active plus2probes); recovery uses its dedicated config. Final strengthened run, committed-source evidence and CI remain pending; no AC70 completion claim yet.

Strengthened denied-write assertion reproduced a real application defect on both projects: revoked Page text PATCH is denied by PostgreSQL but returns503 instead of403 because updatePageText only maps raw SQLSTATE, while the actual DB wrapper supplies sanitized reason. Added3unit regressions for denied/conflict/invalid_input; all3failed before the fix. Added sanitized-reason mapping scoped to updatePageText; rebuilding before real recovery rerun. Prior basic recovery PASS remains scoped to read denial/owner editing and does not prove the new denied-write assertion.

Committed-source acceptance evidence: f1fec2a9e63ec1034b2ddb25f67239cda090a5ac pushed/remote verified. npm run test:m01:recovery PASS2/2 in7.9s, desktop2.1/mobile1.5, each tests both owners. Restored71tables/257migrations/8original+variant assets, real exact-byte authenticated reads, persisted edits, revoked read/write403 denial and expired401. Artifact4/4, unit252/252, requirements18/18, lint/typecheck/build pass; independent reviewer approved final scoped source and Page text reason mapping. Report Stage05.82 and sanitized Stage-05-Recovery-f1fec2a.json record exactsource/filehashes, commands, scope and unavailable broader production policy. All3criteria checked, retained in-review pending final-source CI691 and overall gates. Generated DB/bucket cleanup completed.

Individual acceptance after rereading all3criteria, scope and implementation notes: protected synthetic operator engine performs consistent encrypted/authenticated database+asset capture, actual source destruction, isolated restoration, row/asset/migration integrity and identity/ACL checks. Committed b2edd7c recovery rerun passed2/2 (7.4s), both owners on both devices,71tables/8real assets/257migrations, corruption+replay rejection, expired/revoked read/write denial and authorized persisted edit. Sanitized exact-SHA/filehash evidence is Docs/BuildReports/Stage-05-Recovery-b2edd7c.json; command npm run test:m01:recovery. Independent reviewer approved engine and assertions. CI692 now SUCCESS including isolated recovery and all preceding gates, satisfying the previously pending CI condition. Production operator deployment, retention/RPO/RTO and broader M10 user-facing workflows are not asserted. M01 scoped AC70 fulfilled; final Stage05 source audit remains open.
<!-- SECTION:NOTES:END -->

