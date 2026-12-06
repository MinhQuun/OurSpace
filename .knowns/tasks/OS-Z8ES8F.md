---
id: OS-Z8ES8F
title: M01 — Persist a Photobook Page image with an M02 usage link
status: done
priority: high
labels:
  - stage04
  - m01
  - m02
  - p0
  - page-media
  - database
  - authorization
createdAt: '2026-12-05T08:46:27.857Z'
updatedAt: '2026-12-05T14:15:27.407Z'
completedAt: '2026-12-05T14:15:27.407Z'
timeSpent: 0
parent: OS-K2QJN7
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M02-41
  - AC-M02-42
  - PB-09
---
# M01 — Persist a Photobook Page image with an M02 usage link

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add the minimal canonical Page-image persistence command needed by the M02 Asset Picker. Store only source Media/Variant identifiers in the Page Element and atomically register its M02 usage reference; do not copy binary data. Retain version fencing and current M01/M02 ACL enforcement.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A Page image element has stable placement, source Media ID and optional ready Variant ID; the M02 original and variant remain owned by M02, with no binary reupload or clone.
- [x] #2 The write atomically validates authenticated source read/current lifecycle, Page membership/current lifecycle, Owner/Editor Page write permission, expected Page version, ready variant ownership, and the existing M02 consumer-write policy; any failure leaves both Page and usage records unchanged.
- [x] #3 Retries using the same command ID and payload return the same Page result with one active usage reference; reusing that command ID with different payload conflicts, and source deletion never cascades into Page records.
- [x] #4 Fresh PostgreSQL tests cover valid placement, repeated command, conflicting replay, unauthorized source/Page, stale version, ready variant, no binary copy, and usage unlink/revoke without deleting the Page or source. Lint, typecheck, unit, requirements, build, and relevant integration checks pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect current M01 Page data, `edit_photobook_page_text`, M02 `register_media_usage_link`, and the approved resource ACL rules. 2. Add an additive M01 SQL command that checks the expected Page version and Owner/Editor/Page privacy rules, calls the M02 usage contract in the same PostgreSQL transaction, and stores the image ref as a Page element without binary fields. Derive a stable internal usage command ID from the caller's M01 command ID so retries are atomic/idempotent. 3. Add strict `PhotobookService` validation and authenticated bounded HTTP route handling with conflict/denial mapping. 4. Extend fresh DB regression coverage for ACL, version, variant, retry, and no-copy semantics. 5. Run local checks, inspect the staged diff for secrets, commit/push the DB/API slice to master, then record evidence in Build Report and close this subtask.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Completed as source commit 4dc534c795bc28e0227d990765d7aa2464a2b700 (pushed to origin/master and confirmed by GitHub fetch). Evidence: lint/typecheck pass; Vitest 31 files/145 tests; requirements 18/18; build 105 static pages; isolated PostgreSQL test_m01_photobook_page_media_atomic_usage_link_and_explicit_share pass; authenticated desktop/mobile E2E 2/2 with rendered protected variant and one M02 usage link; staged diff and secret-pattern scan clean.
<!-- SECTION:NOTES:END -->

