---
id: OS-V5F2EN
title: Stage07.12 — M03 Trash, portability and recovery
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:26:59.557Z'
updatedAt: '2026-12-25T05:34:06.315Z'
completedAt: '2026-12-25T05:34:06.315Z'
timeSpent: 0
assignee: codex
---
# Stage07.12 — M03 Trash, portability and recovery

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-08 · AC-M03-73–76,80. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Impact, 30-day restore with stable IDs, no cascades or revived grants. Current ACL on export.
- [x] #2 Prove isolated restore with links, hidden content and ACL, desktop/mobile and PostgreSQL.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Trash, portability and recovery, exercise AC-M03-73–76,80, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
07.12: migrations 0337–0338, shared Trash and M03 scoped M10 backup/export sections. PostgreSQL isolated clone restores owned IDs and links, preserves current grants, withholds revoked grants, reports missing media; expiry and purge tested. Selected M03/M05 21/21, authenticated desktop/mobile 34/34 on ourspace_m03_1798176689702, lint, typecheck and build pass. Self-reviewed AC73–76,80. Full gate remains OS-787P8V.
<!-- SECTION:NOTES:END -->

