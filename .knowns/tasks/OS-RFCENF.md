---
id: OS-RFCENF
title: Stage07.06 — M03 Visits and participant attribution
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:25:57.757Z'
updatedAt: '2026-12-25T02:41:30.950Z'
completedAt: '2026-12-25T02:41:30.950Z'
timeSpent: 0
assignee: codex
---
# Stage07.06 — M03 Visits and participant attribution

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-05 · AC-M03-35–39,47,51. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Separate dated visits, including same day, optional activity, own confirmation only, no accidental duplicate.
- [x] #2 History, sharing, private counts, edit and delete with no cascade. Verify database and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Visits and participant attribution, exercise AC-M03-35–39,47,51, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage 07.06: migration 0331, Visit history/form, participant confirmation, explicit sharing and delete without cascade. PostgreSQL test_m03_visits_history_and_participants 1/1; authenticated desktop/mobile visits.spec 2/2; lint, typecheck, build passed. Source base 19aa702755b0f4aa0f1504b5cdab50c1175036d0 plus current milestone changes. Final source SHA and integrated Quality recorded in stage report after push.
<!-- SECTION:NOTES:END -->

