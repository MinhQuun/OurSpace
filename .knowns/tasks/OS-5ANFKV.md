---
id: OS-5ANFKV
title: Stage04 - Recover pending uploads by file reselection
status: done
priority: medium
labels: []
createdAt: '2026-11-26T01:37:51.598Z'
updatedAt: '2026-11-26T06:17:25.813Z'
completedAt: '2026-11-26T06:17:25.813Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Recover pending uploads by file reselection

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Reloaded page can fetch owner pending intents and reselect matching bytes without new reservation.
- [x] #2 Wrong file is rejected locally; desktop/mobile real tests prove one completed media after recovery.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Separate recovery panel with paginated server data and hash check; enqueue existing upload ID. Preserve no browser private persistence.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Pushed2838620a85b177b4c55d5ddea34c6dfa2a5bdd0b remote verified at push. Desktop/mobile recovery2/2 PASS8.7s; lint/typecheck/build PASS.
<!-- SECTION:NOTES:END -->

