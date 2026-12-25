---
id: OS-JBE1ZV
title: Stage07.05 — M03 Plan lifecycle and DEC-05
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:25:49.915Z'
updatedAt: '2026-12-25T01:53:00.405Z'
completedAt: '2026-12-25T01:53:00.405Z'
timeSpent: 0
assignee: codex
---
# Stage07.05 — M03 Plan lifecycle and DEC-05

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-04 · AC-M03-30–33,78. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Postpone, reschedule, complete and cancel with explicit DEC-05 choices. Unlink preserves source and Event according to choice.
- [x] #2 Check unavailable links, revisions, no automatic Visit or Review, ACL and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Plan lifecycle and DEC-05, exercise AC-M03-30–33,78, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration 0330 adds plan lifecycle postpone/complete/cancel with explicit DEC-05 choices and lastTransition/canCancel. Postpone keeps Place/notes/budget/participants and linked M05 Event; reschedule reuses one Event. Complete requires explicit confirmation, never auto-creates Visit/Review and exposes separate Add Visit CTA. Past time never auto-completes. Cancel requires confirmation and explicit choice when linked: keep Event and unlink, cancel source plus request M05 Event cancel reporting each side outcome, or cancel Event only when permitted. Unavailable/private Event is marked unavailable at source without changing Event; Place/Wishlist preserved. PostgreSQL 7/7 (3 new lifecycle cases) and Playwright lifecycle.spec.ts passes on desktop and Pixel 7. AC-M03-30-33 verified; Plan portion of AC-M03-78 verified on Pixel 7, Visit/Review/Random portions remain with 07.06/07.09 and final 07.13.
<!-- SECTION:NOTES:END -->

