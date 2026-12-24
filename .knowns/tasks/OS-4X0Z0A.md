---
id: OS-4X0Z0A
title: Stage07.11 — M03 Trip stop and Visit expense references
status: todo
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:26:51.321Z'
updatedAt: '2026-12-24T09:26:56.531Z'
timeSpent: 0
assignee: codex
---
# Stage07.11 — M03 Trip stop and Visit expense references

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-08 · AC-M03-63,70–72. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Use one M03 Place ID through an authorized M04 stop contract, never infer a Visit.
- [ ] #2 Use confirmed visible M07 expenses only, preserve Visit on error and avoid duplicates on retry. Prove ACL, failure and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Trip stop and Visit expense references, exercise AC-M03-63,70–72, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

