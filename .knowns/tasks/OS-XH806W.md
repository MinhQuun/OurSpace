---
id: OS-XH806W
title: M02 — Generate private media export artifacts with execution-time ACL checks
status: done
priority: high
labels:
  - stage04
  - m02
  - export
  - p0
  - authorization
createdAt: '2026-12-01T23:58:26.811Z'
updatedAt: '2026-12-30T02:17:06.208Z'
completedAt: '2026-12-03T05:16:54.857Z'
timeSpent: 105519
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# M02 — Generate private media export artifacts with execution-time ACL checks

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement a durable worker slice for queued M02 exports using private storage, bounded processing and current authorization checks. Do not mark M02 P0 complete until artifact delivery/revocation behavior and UI criteria pass.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Worker claims queued export jobs durably without double processing and records bounded progress.
- [x] #2 Worker reads only originals currently downloadable by the requesting actor and verifies storage length and SHA-256.
- [x] #3 A private completed artifact is downloadable only after an execution-time ACL recheck; authorization failure does not release bytes.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect approved M02 export rules, queue schema, ACL rules and private Storage transport. 2. Add a transactional worker claim/read/finalize contract with runtime grants and a synthetic PostgreSQL test. 3. Implement a bounded server worker that packages verified authorized originals into a private artifact. 4. Add an authenticated download path that rechecks current ACL before releasing artifact bytes. 5. Run lint, typecheck, unit, requirements, database and build checks; inspect diff/secrets; commit and push to origin/master; update Build Report with SHA and remaining ACs.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Starting continuation after durable request API. Existing export endpoint truthfully reports queued; no artifact or download currently exists.

Read Docs/04_OURSPACE_REVIEW_FINDINGS.md on 2026-12-02 before resuming fixes. Review checkpoint is for 1a463b7, reports no confirmed/open findings, and explicitly leaves this task incomplete/unvalidated. After that checkpoint, ZIP builder unit coverage ran 2/2 PASS; migration 0164, worker integration, and artifact delivery remain unvalidated/open.



2026-12-02 continuation after reading Docs/04_OURSPACE_REVIEW_FINDINGS.md: implemented migration 0164, private artifact generation, per-item Storage/integrity skip with global failure, pre-read aggregate bounds, lease extension, authenticated artifact delivery with post-Storage ACL/metadata recheck, private media-exports bucket provisioning, and bearer-protected worker polling invoker. Validation: Vitest 24 files/83 tests, lint, typecheck, build, requirements 11/11, test:database 8/8, full randomized PostgreSQL integration 67/67 before lease renewal + focused artifact ACL/idempotency/lease renewal 1/1 afterward, test:storage 6/6 including private export artifact write/read/delete, Python compilation and diff check. Review findings REV-0001/2/4/5/6/7 are fixed pending review; REV-0003 verified fixed; REV-0008 remains open for peak memory amplification. No combined live HTTP+DB+Storage E2E, production worker supervision, export UI, or memory-bound redesign yet. Leave ACs unchecked; task and Stage04 P0 are not complete. Commit SHA will be added after push.



Implementation commit `33f53662eb36a7ca1706261ea710bde1f270b118` (`feat(m02): generate and deliver private media exports`) pushed to `origin/master`; exact remote SHA verified. Repository history audit scanned 2,045 blobs: no detected secrets; three approved media items were flagged for manual binary review and the Product Owner confirmed they may be public. Peak-memory finding REV-0008 remains open; do not mark this task complete.

M02 export UI slice committed and pushed to master: 65b71a6fb56eafa2933eca7507b767598f20cd79. Migration 0165 adds actor-scoped progress listing while 0164 remains checksum-identical. Verification: lint, typecheck, unit tests 24 files/83, requirements 11/11, production build, focused PostgreSQL artifact test 1/1 on a fresh randomized database, UI E2E 4/4 across desktop/mobile and 390/1280px. E2E intercepts export API; full worker+HTTP+DB+Storage E2E still open. REV-0009 verified fixed. REV-0008 memory remains open; task acceptance criteria remain unchecked.

Follow-up: migration 0165 applied to the local dev DB through the checksum-aware runner (0161 history left untouched); runtime execute grant confirmed. E2E now calls the real authenticated GET /api/media/export before the UI's intercepted action checks; 4/4 desktop/mobile viewport cases passed. `npm run lint` and `npm run typecheck` passed after the test change. REV-0009 endpoint verification is met; REV-0008 memory and REV-0010 cancellation remain open. Acceptance criteria remain unchecked.

2026-12-02: pushed actor-authorized export cancellation as 9b5c00ce88352492dc4e9acbb8e50989394336b2. Lint/typecheck/build, Vitest 25 files/87 tests, requirements 11/11, fresh PostgreSQL cancellation integration 1/1, desktop/mobile live export E2E 4/4 passed. Keep all acceptance criteria unchecked; real private-Storage upload/cancel/completion race, export memory bounds, full M02 P0 remain open. See Docs/04_OURSPACE_REVIEW_FINDINGS.md.

2026-12-02: REV-0008 streaming implementation pushed as a229663820c35da749476c38067efa2264d646f1; bounded ZIP/Storage/app response streams preserve the 500 MiB technical cap. Lint/typecheck/build, 89 Vitest tests, requirements 11/11, local Storage integration 6/6, desktop/mobile E2E 4/4 passed. REV-0008 remains pending review until maximum-size/concurrent worker RSS is measured. Continue review findings and earliest incomplete Stage04 work; no P0 AC marked.



REV-0010 storage race evidence pushed in 72bdff539f9dc9e85882a4d511248234f5b2c336. `npm run test:m02:storage-race` passed 2/2 on local private Storage: artifact object is deleted when cancellation wins after upload, and remains readable when completion wins. This test uses mocked DB outcomes; the existing randomized PostgreSQL cancellation test covers transaction/actor fencing separately. Independent combined DB/Storage review remains pending; do not mark the overall export task done.



2026-12-02 live artifact delivery follow-up: added `npm run test:m02:artifact-live`, which uses the real local PostgreSQL runtime role, local private Storage, actual MediaExportWorker, authenticated artifact HTTP handler, and two real sessions/accounts. PASS 1/1: partner receives a valid private ZIP with exact source bytes; revoking `can_download` during Storage verification makes the same handler return 404 without releasing bytes. `npm run db:runtime` restored the documented runtime-function grants. A fresh disposable PostgreSQL migration regression for `test_m02_media_export_artifact_acl_at_completion_and_delivery` passed 1/1 and applied all current migrations. The shared local DB's `npm run db:migrate` remains blocked by its pre-existing checksum mismatch for 0161; no historical checksum or Git history was rewritten. Current validations: lint, typecheck, unit 25 files/94 tests, requirements 15 tests, repository audit, npm audit 0 high-or-higher vulnerabilities, production build all pass. Commit `27fa808b6a6b32c4304b10b1fa73c94b319a31b3` pushed to `origin/master`; acceptance criteria remain unchecked pending review of worker ACL/progress, managed runtime supervision, and remaining M02 gallery P0.

2026-12-02: local supervised worker task OS-0MYCS7 completed in commit 566149da91cd798ad91c65d3dba5ac1eb0716baa, pushed and remote-verified. Compose worker ran against empty local queue; after app stop it kept running and retried, and after app restart it resumed successful 200 idle polls (restart count 0). Worker runtime live integration now 2/2; test suite 25/95, requirements 17/17, lint/typecheck/build pass. Parent ACs remain unchecked; M02 P0/Stage04 remain incomplete.



2026-12-02 verification continuation: live PostgreSQL + private Storage + actual worker/artifact HTTP suite `npm run test:m02:artifact-live` passed 1 file/3 tests; media export desktop/mobile E2E passed 4/4 at 390px/1280px; fresh randomized PostgreSQL library (1,005 items/keyset/multipart/ACL), export variant+artifact ACL/expiry, and bounded cleanup/retry tests passed 3/3; lint, typecheck, Vitest 25/95, requirements 17/17, production build all passed. Parent implementation ACs are now checked and status is in-review. Reviewer-owned REV-0004/5/6/7/8/10 and independent review of implementation findings remain open/pending; no Stage04/M02 P0 completion is claimed.

2026-12-03 independent continuation evidence: fresh randomized DB tests for full-library pagination, variant/artifact ACL/expiry, and bounded cleanup passed 3/3; desktop/mobile media export UI passed 4/4 at 390px/1280px; live PostgreSQL + private Storage + worker + authenticated HTTP artifact suite passed 3/3; private Storage integration passed 6/6; targeted cleanup runner tests passed 4/4. Current master Quality gates run also passed lint/typecheck/unit/requirements/history audit/npm audit/build/general E2E/full DB suite/DB runtime/Storage/database/auth-environment/auth tests and was executing the final auth HTTP suite at the time of this note. These are implementation/evidence task completions only; reviewer-owned Docs/04 statuses remain unchanged and must not be claimed closed.

2026-12-04 preparation: Added a portable one-shot Node cleanup runner (`npm run cleanup:media-export`) for expired artifacts and failed library part orphans. Added the six cleanup RPC grants to fresh runtime provisioning and migration 0190 for existing runtime roles. This prepares the job for a managed scheduler, but no production target/credentials/schedule exists and DB/Storage runtime-role behavior has not been exercised; REV-0015 remains OPEN and the task is not complete.



2026-12-04 REV-0005 verification: migration 0193 and runtime allowlisting now queue uncommitted media-export objects for bounded orphan cleanup when a worker loses its lease after upload. Both standard and library export paths use this fence. Worker/finalization Vitest passed 14/14. A temporary database applied all 194 migrations and verified the 120-second progress renewal, no early second-worker claim, reclaim after expiry with a new lease, stale completion rejection, and orphan cleanup claim/finish. The Docker-backed Python harness could not start because Docker Compose execution was unavailable; the equivalent SQL sequence passed directly on the disposable database. The broader M02 task remains done; REV-0004/0007/0008/0015 deployment/runtime evidence remains separate.

2026-12-05 revalidation: `npm run test:db` passed 77/77, including `test_m02_media_export_stale_upload_is_reclaimed_and_queued_for_cleanup` after correcting role cleanup ordering. This verifies the migration 0193 lease-reclaim/orphan-cleanup path on a fresh randomized PostgreSQL database.

04.145 · Review 8f47d8af phát hiện phần tiến độ library chưa checkpoint có thể bị đếm hai lần sau crash và khoảng trống cleanup khi upload xong nhưng worker dừng. Kế hoạch bổ sung migration phục hồi theo media_export_items, đặt trước biên nhận cleanup, bảo vệ artifact có tham chiếu, một giới hạn chung và thử lại trên DB/Storage cô lập. Giữ lịch sử task cha, không thay tiêu chí production.

04.148 · Nghiệm thu implementation M02 trên 6d67fe34ed31efb4d74e4f8399be08deb45d7413. runtime_review xác nhận lại REV-0007 và REV-0015, stream_review xác nhận REV-0004 và REV-0008. Worker, quyền khi giao file, lease, retry và cleanup đạt local. Giữ lịch sử done của task cha. Quality #810 attempt 1 đạt 9/9, 275/275 PostgreSQL, 426 unit, 21 requirements. https://github.com/MinhQuun/OurSpace/actions/runs/52659498702 . Theo PO ngày 30/12/2026, phần production EXTERNAL_BLOCKED thuộc OS-4G1B04, OS-X1B120, OS-VA3EQ0, OS-0JGV3C và OS-WHNT83. Chặn bật export đến khi xác minh đủ cả năm. Xem Docs/BuildReports/Stage-04-Media-Library.md.
<!-- SECTION:NOTES:END -->

