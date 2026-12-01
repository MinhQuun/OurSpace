---
id: OS-C8FAEJ
title: Stage04 — Verify shared album revocation in gallery
status: done
priority: medium
labels: []
createdAt: '2026-11-29T07:07:35.737Z'
updatedAt: '2026-11-29T07:10:07.978Z'
completedAt: '2026-11-29T07:10:07.978Z'
timeSpent: 0
---
# Stage04 — Verify shared album revocation in gallery

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.83: real browser proof shared album does not expose private media; current album revocation removes title/results on page revalidation while preserving selected UUID.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Shared album with private media shows album choice but no media.
- [x] #2 Separate media grant reveals member; album grant revocation removes title/results on revalidation and preserves filter.
- [x] #3 Desktop/mobile real browser tests and lint/typecheck pass; commit/push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Extend existing two-account real-upload browser scenario before metadata tests; keep remaining permission assertions intact.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Actual desktop/mobile shared album/media ACL scenario2/2 PASS1.2m; lint/typecheck PASS. Revalidation proves title and media removal on album revoke, current media grant survives independently.

Pushed5f0f346d8fd507dab1ef23026c941057b919223f; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

