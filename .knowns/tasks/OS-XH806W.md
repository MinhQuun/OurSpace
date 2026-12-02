---
id: OS-XH806W
title: M02 — Generate private media export artifacts with execution-time ACL checks
status: in-progress
priority: high
labels:
  - stage04
  - m02
  - export
  - p0
  - authorization
createdAt: '2026-12-01T23:58:26.811Z'
updatedAt: '2026-12-02T02:08:06.074Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# M02 — Generate private media export artifacts with execution-time ACL checks

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement a durable worker slice for queued M02 exports using private storage, bounded processing and current authorization checks. Do not mark M02 P0 complete until artifact delivery/revocation behavior and UI criteria pass.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Worker claims queued export jobs durably without double processing and records bounded progress.
- [ ] #2 Worker reads only originals currently downloadable by the requesting actor and verifies storage length and SHA-256.
- [ ] #3 A private completed artifact is downloadable only after an execution-time ACL recheck; authorization failure does not release bytes.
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
<!-- SECTION:NOTES:END -->

