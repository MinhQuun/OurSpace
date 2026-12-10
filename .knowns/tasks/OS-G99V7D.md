---
id: OS-G99V7D
title: Stage05.64i — atomically restore an owner publication into a new Draft revision
status: in-review
priority: high
labels:
  - stage05
  - m01
  - p0
  - publication-history
  - restore
  - authorization
  - database
createdAt: '2026-12-10T01:13:51.511Z'
updatedAt: '2026-12-10T01:41:37.501Z'
timeSpent: 1572
---
# Stage05.64i — atomically restore an owner publication into a new Draft revision

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB-11 / UC-M01-12. Add the owner-only transactional restore backend: preserve the pre-restore Draft as immutable revision evidence, restore only currently authorized publication content, increment collaboration generations so stale sessions cannot overwrite it, and return precise conflicts without partial writes.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Only the active Photobook owner can restore a publication belonging to the same Book; malformed, cross-Book, revoked, or unauthorized requests fail closed with no mutation.
- [x] #2 One database transaction captures the exact pre-restore Draft as immutable revision evidence, restores the selected historical Book/Page content as a new Draft state, and never mutates or deletes prior publication snapshots.
- [x] #3 Current Page and M02 media authorization is checked for every restored Page/media reference; inaccessible or invalid references reject the entire restore without partial content changes.
- [x] #4 Every affected Page collaboration generation advances atomically so prior CRDT state is archived and old sessions cannot apply or replay writes over restored content.
- [x] #5 Fresh PostgreSQL tests verify owner success, authorization failures, immutable prior history and Draft evidence, media ACL/revocation behavior, generation archival, and rollback on rejected restore.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Verify PB-11 UC-M01-12 and current review findings for publication restore. 2. Inspect current publish snapshot schema, Draft/Page persistence, media authorization and generation transition. 3. Implement one SECURITY DEFINER transaction with runtime-only grant and strict owner/version/media checks. 4. Add real PostgreSQL migration regression and run migration/integration, lint, typecheck, unit and relevant browser tests. 5. Scan diff for secrets/unrelated files, update the Stage 05 report, commit with required Stage/Related body, push master and verify remote SHA.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation complete in the working tree: migration 0248 atomically captures immutable pre-restore and restored Draft revisions, restores publication metadata and the exact page set, preserves current ACL modes, revokes page grants when removing/reviving Pages, revalidates every image/variant and reader audience, reconciles M02 usage links, archives prior CRDT generations, emits page/outbox notifications, and uses an owner-only versioned idempotent command. Owner restore PostgreSQL integration passed with two Pages, one currently deleted and one extra current Page; media revocation denied with zero partial writes, restored content and media usage, generation archives, idempotent retry, cross-account denial, and immutable publication/revision rows all passed. Full unit suite 46 files/229 tests, lint, typecheck, and Next production build (109 routes) passed; generated integration test Python compiled. No production config or data used.
<!-- SECTION:NOTES:END -->

