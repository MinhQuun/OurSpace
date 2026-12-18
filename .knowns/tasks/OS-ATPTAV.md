---
id: OS-ATPTAV
title: Stage05.95 — complete safe personal Undo for all core canvas changes
status: todo
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:11.537Z'
updatedAt: '2026-12-12T23:08:11.537Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-21
  - AC-32
  - M01 §8.8
---
# Stage05.95 — complete safe personal Undo for all core canvas changes

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §§6.5/8.8 PB07 AC21 requires safe personal undo. Current CanvasHistoryKind only covers layout/transform/state/crop/delete. Add creation, text/typography/style/background histories while preserving peer edits, idempotent retry and deleted-target recovery; integrate newly added element operations. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

