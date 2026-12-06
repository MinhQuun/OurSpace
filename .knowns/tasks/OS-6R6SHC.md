---
id: OS-6R6SHC
title: Stage04 — Explicit private-media choice in Photobook Asset Picker
status: done
priority: high
labels:
  - stage04
  - m01
  - m02
  - p0
  - asset-picker
  - privacy
  - authorization
createdAt: '2026-12-05T14:37:56.158Z'
updatedAt: '2026-12-05T15:29:52.482Z'
completedAt: '2026-12-05T15:29:52.482Z'
timeSpent: 0
parent: OS-K2QJN7
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M02-41
  - AC-M02-42
  - PB-09
---
# Stage04 — Explicit private-media choice in Photobook Asset Picker

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Honor the approved Photobook flow when a private source is selected for a shared Page. Require an explicit Keep Private, Share Existing, or Create Shared Copy decision; keep M02 as the owner of sharing/copy semantics and M01 as owner of Page placement. Do not alter approved decisions or copy/upload the original implicitly. Cover unauthorized actors, retries, access after revoke/trash, and desktop/mobile UX.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An authenticated Owner/Editor selecting private M02 media for a shared Photobook Page receives explicit Keep Private, Share Existing, and Create Shared Copy choices that describe who can see the selected source/use; no share/copy occurs without the selected confirmation.
- [x] #2 Keep Private makes no cross-user grant and does not place bytes readable by the other Page audience; Share Existing grants only current Page audience access through the M02 contract, while Shared Copy creates a distinct M02 asset and leaves the private source unchanged.
- [x] #3 Sharing/copy and Page placement honor current Book/Page/source authorization and expected version, execute atomically with idempotent command receipts, and reject stale or altered retries without duplicate links/copies.
- [x] #4 Authenticated desktop/mobile E2E verifies each decision, partner visibility and source privacy, shared-copy identity, reload, and unavailable/revoked source behavior; fresh PostgreSQL plus lint, typecheck, unit, requirements and build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Re-read PB-09 and approved M02 explicit-share decisions, then inspect the existing M02 share contract and M01 media-placement command. 2. Add the smallest M01 orchestration endpoint/database command that invokes M02 Share Existing or Shared Copy and then places the resulting current-ACL-readable reference transactionally. 3. Add an accessible explicit decision state in the picker; Keep Private exits without creating a grant or placement. 4. Extend fresh PostgreSQL tests for audience, owner/editor ACL, retry/conflict, source/copy identity and privacy. 5. Extend authenticated desktop/mobile E2E for choices, partner visibility, and post-revoke/trash reload. 6. Run focused and full checks, inspect staged diff, commit/push task-sized source, then update the Build Report and Knowns evidence.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Completed Stage04.4 with migration 0199, an atomic/idempotent M01 orchestration of M02 Share Existing/Shared Copy plus Page placement, explicit Keep Private/Share Existing/Create Shared Copy choices, safe retry retention, and database-error mapping. Validation: lint, typecheck, Vitest 31 files/147 tests, requirements 18/18, build (105 pages), fresh PostgreSQL regression test_m01_private_page_media_requires_explicit_share_or_copy, authenticated desktop/mobile E2E 2/2 including Viewer denial and post-revoke placeholder. Source commit and Build Report checkpoint to follow; overall Stage04 and 00-15 Goal remain open.
<!-- SECTION:NOTES:END -->

