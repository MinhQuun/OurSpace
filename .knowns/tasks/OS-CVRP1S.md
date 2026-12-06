---
id: OS-CVRP1S
title: Stage05.16 — M01 Diary-to-Photobook immutable Snapshot
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - diary
  - snapshot
  - privacy
  - e2e
createdAt: '2026-12-06T03:51:48.378Z'
updatedAt: '2026-12-06T03:51:48.378Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md
fulfills:
  - D10
  - AC-48
  - AC-54
  - AC-55
  - AC-57
---
# Stage05.16 — M01 Diary-to-Photobook immutable Snapshot

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the approved DI-04 Copy as Snapshot flow from an owner-readable Diary entry into an editable Photobook page. Enforce current Diary read and Book/Page edit authorization in PostgreSQL, require explicit confirmation before private Diary content is copied into a shared destination, preserve Diary privacy, store a provenance reference that does not cascade, and ensure edits/deletion of either source or snapshot do not silently mutate the other. Cover API/database and responsive desktop/mobile flow with randomized two-account PostgreSQL E2E.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Owner can select only a Diary entry currently readable by them and only a Photobook/Page they can edit; unauthorized direct requests reveal no Diary content and do not change the destination.
- [ ] #2 Copy as Snapshot copies the selected Diary content and currently readable media identifiers at confirmation time; editing the resulting Page content never mutates the Diary entry.
- [ ] #3 If the source Diary is private and the destination Book/Page is shared, require an explicit confirmation describing that only the selected snapshot becomes visible; source Diary stays private.
- [ ] #4 Deleting or later editing the Diary source does not remove or change the existing Photobook snapshot; provenance is non-cascading and can be displayed only while the viewer may read the source.
- [ ] #5 Authenticated desktop and mobile tests with randomized owner/partner accounts verify success, independent edits, source mutation/deletion retention, private-source confirmation, and denied Book/Page access.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Review approved DI-04, AC-48/54/55/57, current M01/M02 database ownership and existing Page command/idempotency patterns. 2. Add an atomic M01 snapshot command that rechecks current source and destination permissions and records immutable copied content plus non-cascading provenance. 3. Add authenticated API and responsive Diary detail → choose Book/Page → preview/explicit share confirmation UI. 4. Add service/database/API tests and randomized desktop/mobile E2E. 5. Run lint, typecheck, relevant Vitest, requirements, fresh database regression, E2E, and build; review diff/secrets; commit and push this logical task; verify remote and update Build Report.
<!-- SECTION:PLAN:END -->

