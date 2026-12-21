---
id: OS-YK2W24
title: Stage06.14 — M05 recovery and reminder replay protection
status: todo
priority: high
labels:
  - stage06
  - M05
  - P0
createdAt: '2026-12-21T09:32:29.935Z'
updatedAt: '2026-12-21T09:35:17.648Z'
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
- [ ] #1 Restore the synthetic backup into a new database and verify canonical identities, edits, exceptions, links, grants, invitations and Trash records.
- [ ] #2 Prove stale or processed reminders do not replay and revoked users cannot see restored data. Record evidence and clean up isolated fixtures.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inventory the calendar tables and restore dependencies. Build an isolated backup fixture and restore it into a separate synthetic database. Exercise current ACL, linked references and reminder idempotence before cleaning up both databases.
<!-- SECTION:PLAN:END -->

