---
id: OS-HM9HS6
title: Stage04 — HTTP atomic album sharing decision
status: done
priority: medium
labels: []
createdAt: '2026-11-29T12:27:12.544Z'
updatedAt: '2026-11-29T12:30:34.601Z'
completedAt: '2026-11-29T12:30:34.601Z'
timeSpent: 0
---
# Stage04 — HTTP atomic album sharing decision

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.90: strict mode/sourceVersion/confirmed DTO dispatches atomic album decision, explicit runtime grant, real HTTP privacy/copy/retry tests.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Strict explicit sharing DTO, canonical bigint version and no client recipient override.
- [x] #2 HTTP private/copy/share identity and retry semantics match database command; source remains private for copy.
- [x] #3 Lint/typecheck/build and real HTTP checks pass, isolated push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Extend existing POST with mode-dispatch to validated service method; grant only atomic function. Add actual two-account HTTP album sharing scenario and invalid DTO cases.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Provision/lint/typecheck/build PASS; actual HTTP14.5s PASS after fixture fixes (atomic Space creation, existing404 privacy contract). Three modes/retry/version/invalid DTO/frozen denial covered. UI context still pending.

Pushedb7e64f4e6bb9c048764d5467575b691343c06eb6; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

