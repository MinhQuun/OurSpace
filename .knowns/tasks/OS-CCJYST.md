---
id: OS-CCJYST
title: Stage08.04 — M04 M03 opt-in Visit link and M05 canonical Calendar two-way sync
status: todo
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:46.004Z'
updatedAt: '2026-12-25T14:49:46.004Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-21,AC-M04-22,AC-M04-45,AC-M04-46,AC-M04-47
---
# Stage08.04 — M04 M03 opt-in Visit link and M05 canonical Calendar two-way sync

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-05. D17,D19. AC-M04-21..22,45..47. TP-14.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Completed Activity never auto-creates Visit; suggest existing M03 Visits to link or create new Visit with explicit confirmation and retry idempotency.
- [ ] #2 Reuse M05 atomic Event create/link/sync/DEC-05 cancel choices; handle partial Trip reschedule sync failure, conflict, Pending/Failed and retry without duplicates.
<!-- AC:END -->

