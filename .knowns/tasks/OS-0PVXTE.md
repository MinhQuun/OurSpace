---
id: OS-0PVXTE
title: Stage06.15 — M05 linked content and scheduled reveal privacy
status: todo
priority: high
labels:
  - stage06
  - M05
  - P0
createdAt: '2026-12-21T09:32:36.312Z'
updatedAt: '2026-12-21T09:35:11.317Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D20
  - AC-M05-60..63
  - M05 §23.1
---
# Stage06.15 — M05 linked content and scheduled reveal privacy

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete M05-side source contracts for linked Media, Diary, Special Moments and other approved integrations with per-source authorization. Protect linked metadata across calendar, notifications, search and export.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 M01/M02 references remain independent and unavailable links are hidden without deleting the Event or granting source access.
- [ ] #2 M08 unrevealed content and time metadata remain protected even on shared anniversaries. Verify before and after reveal and after revoke.
- [ ] #3 Audit M06/M09/M10 contracts and prove allow/deny paths in PostgreSQL and authenticated desktop/mobile tests.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Trace resource and reveal checks at source, mapping each approved contract to M05. Implement reference-only links and per-viewer projections. Exercise denial, revoke, deletion, reveal and replay on fresh PostgreSQL and both browser projects.
<!-- SECTION:PLAN:END -->

