---
id: OS-C8DPNT
title: Stage08.05 — M04 Archive, 30-day Trash, Basic Export and isolated Backup/Restore
status: todo
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:48.776Z'
updatedAt: '2026-12-25T14:49:48.776Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-09,AC-M04-55,AC-M04-62,AC-M04-63,AC-M04-64,AC-M04-68
---
# Stage08.05 — M04 Archive, 30-day Trash, Basic Export and isolated Backup/Restore

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-07, P0-M04-08. D22. AC-M04-09,55,62..64,68. TP-18.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Distinguish Archive, Cancel and 30-day Trash; purge/restore never cascade-delete M01/M02/M03/M05/M07 sources and never resurrect revoked grants.
- [ ] #2 Permission-filtered Basic Export (JSON) and isolated DB Backup/Restore drill preserve IDs, valid links and report missing/revoked references.
<!-- AC:END -->

