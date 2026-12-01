---
id: OS-NSPK9V
title: Stage04 — Album cover selection and preview UI
status: done
priority: medium
labels: []
createdAt: '2026-11-30T06:53:00.847Z'
updatedAt: '2026-11-30T11:40:50.843Z'
completedAt: '2026-11-30T11:40:50.843Z'
timeSpent: 0
---
# Stage04 — Album cover selection and preview UI

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.100: selected album cover picker from loaded gallery results, safe preview fallback, set/clear retry and version conflict using cover API. Desktop/mobile real media test.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Choose loaded album media as cover or clear to default with explicit save; preview uses authorized endpoint and fallback.
- [x] #2 Cover draft/pending command freezes version and retry payload, shares dirty safeguards without metadata overwrite.
- [x] #3 Real media desktop/mobile set/clear/lost-response and preview-failure tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Extend AlbumEditor with exclusive cover draft, immutable PUT command, original selection version, reusable image fallback; pass loaded gallery choices. Run real PNG E2E with response-loss retry and clear, plus metadata regressions; validate/scan/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/build PASS; metadata desktop/mobile PASS; actual PNG cover desktop16.4s/mobile16.6s PASS, last-run.json passed after runner handle expired. PUSHED c9c7f0d6a0945b71048ae381155f1c951fd4b2b1; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

