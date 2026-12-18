---
id: OS-SBT0RV
title: Stage05.64d — Read an authorized publication snapshot
status: done
priority: medium
labels: []
createdAt: '2026-12-09T13:33:19.457Z'
updatedAt: '2026-12-18T10:03:48.400Z'
completedAt: '2026-12-18T10:03:48.400Z'
timeSpent: 198
---
# Stage05.64d — Read an authorized publication snapshot

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB-11 / P0-M01-08. Add an owner-scoped PostgreSQL snapshot read with current Page and media authorization.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Read the selected immutable publication within its book and preserve page order.
- [x] #2 Check current owner session, page readability and protected media references at read time.
- [x] #3 Verify historical content, cross-book denial and loss of media access on fresh PostgreSQL.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Implement migration and runtime provisioning, then run focused real PostgreSQL regression, lint, typecheck and requirements checks.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Fresh PostgreSQL regression passed for historical text and page order, owner-only access, present-day page and media restrictions, invalid variants, and revoked sessions. Lint, typecheck, 227 unit tests, 18 requirements checks and build passed.

PB-11 snapshot read accepted. Review History 2026-12-10 batch 3 covered 7e52b083. Inspected read_owned_photobook_publication (0245 with the later background filter 0271) and test_m01_owner_publication_preview. The passing runtime-role regression checks original title/text and page order after draft edits, excludes a removed page, invalid variant and revoked media ID, and returns no row for non-owner, mismatched Book or publication and revoked session. Verified against Quality #718 on 49c74e89f82b09fe57e6247ea1ed3036cf873e03 (run 50267199371). Acceptance is limited to this task.
<!-- SECTION:NOTES:END -->

