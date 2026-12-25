---
id: OS-V8APHV
title: Stage07.07 — M03 Independent Visit reviews
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:26:07.954Z'
updatedAt: '2026-12-25T02:52:26.485Z'
completedAt: '2026-12-25T02:52:26.485Z'
timeSpent: 0
assignee: codex
---
# Stage07.07 — M03 Independent Visit reviews

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-05 · AC-M03-42–46,50,61,64. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 One private review per author and Visit, optional aspects, validate half steps and ensure only author edits.
- [x] #2 Visible averages and sample size after revoke, missing ratings, live ACL and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Independent Visit reviews, exercise AC-M03-42–46,50,61,64, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementing independent per-author Visit reviews with optional aspects, history and visible-only summaries.

Migration 0332: one review per author/Visit, half-step ratings, optional aspects, author history and independent sharing. PostgreSQL test_m03_review_attribution_and_visible_averages 1/1; authenticated reviews.spec desktop/mobile 2/2, lint/typecheck/build passed. Base 761d9725dde301b940d6c207a806e63d161e3114 plus current milestone.
<!-- SECTION:NOTES:END -->

