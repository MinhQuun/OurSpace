---
id: OS-P2MZTS
title: Stage07.09 — M03 Filtered picker and visible insights
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:26:34.932Z'
updatedAt: '2026-12-25T03:11:48.023Z'
completedAt: '2026-12-25T03:11:48.023Z'
timeSpent: 0
assignee: codex
---
# Stage07.09 — M03 Filtered picker and visible insights

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-07 · AC-M03-55–60,62,78–79. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Intersect search criteria, count distinct visible Place IDs, recheck picker pool and require Plan confirmation.
- [x] #2 Visible samples, months, history and statistics exclude private or trashed children. Prove both devices and source data.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Filtered picker and visible insights, exercise AC-M03-55–60,62,78–79, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Discovery SQL and UI implemented, with visible-only visit/review/preference/list aggregates and rechecked picker pool. Verifying PostgreSQL and responsive E2E.

Migration 0334 and Discover UI. PostgreSQL test_m03_discovery_and_visible_insights 1/1; integration 17/17, unit 375/375, requirements 18/18 and authenticated Places desktop/mobile 28/28. Visible-only counts, distinct Places, monthly visits, shared favorite consent and picker confirmation tested. Base 12e412a4908145ecad1823ef65eabbcda6ac9de4 plus current milestone.
<!-- SECTION:NOTES:END -->

