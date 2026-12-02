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
updatedAt: '2026-12-02T00:14:18.606Z'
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
<!-- SECTION:NOTES:END -->

