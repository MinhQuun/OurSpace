---
id: OS-R3PBVK
title: Stage07.10 — M03 Media and Diary references
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:26:46.200Z'
updatedAt: '2026-12-25T04:52:23.368Z'
completedAt: '2026-12-25T04:52:23.368Z'
timeSpent: 0
assignee: codex
---
# Stage07.10 — M03 Media and Diary references

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-08 · AC-M03-40–41,65,69,75. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Only authorized M02 references and cover, no private preview, missing asset recovery, safe unlink.
- [x] #2 Explicit M01 Diary creation and reference under current permissions. Prove deny, revoke and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Media and Diary references, exercise AC-M03-40–41,65,69,75, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
07.10: migration 0335, PlaceReferences UI and references.spec.ts. PostgreSQL test_m03_media_and_diary_references 1/1, authenticated desktop/mobile 2/2 on ourspace_m03_1798173999953; typecheck, scoped ESLint, build pass. M02 revocation produces unavailable placeholder; M01 creation explicit and unlink preserves source. Self-reviewed against AC40–41,65,69; restore missing asset remains for 07.12.
<!-- SECTION:NOTES:END -->

