---
id: OS-PDQWSH
title: Stage04 - Require resolution before duplicate upload completion
status: done
priority: medium
labels: []
createdAt: '2026-11-26T10:18:33.984Z'
updatedAt: '2026-11-26T10:20:35.847Z'
completedAt: '2026-11-26T10:20:35.847Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Require resolution before duplicate upload completion

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Validated duplicate content without Separate confirmation is rejected before storage; DB rechecks under locks before creating logical media.
- [x] #2 Tests cover direct HTTP bypass, concurrent same-content intents, completed retry, private cross-account isolation and Separate success.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Service preflight after byte validation plus atomic finalize duplicate gate; preserve completed retry; real HTTP and DB tests, adapt explicit duplicate fixtures.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
DB4/4 PASS26.376s; Next HTTP1/1 PASS6.5s; lint/typecheck/build/migration PASS. Commit88c7f7704e0e95372f331d515a43234f9540fa86 pushed; remote verified. Next immediate UI choices; current duplicate recovery browser path requires those controls.
<!-- SECTION:NOTES:END -->

