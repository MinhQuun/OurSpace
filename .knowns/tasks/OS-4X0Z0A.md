---
id: OS-4X0Z0A
title: Stage07.11 — M03 Trip stop and Visit expense references
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:26:51.321Z'
updatedAt: '2026-12-25T05:06:34.588Z'
completedAt: '2026-12-25T05:06:34.588Z'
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
- [x] #1 Use one M03 Place ID through an authorized M04 stop contract, never infer a Visit.
- [x] #2 Use confirmed visible M07 expenses only, preserve Visit on error and avoid duplicates on retry. Prove ACL, failure and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Verify source ACLs, implement Trip stop and Visit expense references, exercise AC-M03-63,70–72, record reviewed evidence before closure.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
07.11: migration 0336 adds bounded M04 stop and M07 personal confirmed expense contracts; Place ID reused, no Visit created by stop. M07 owns payment, allocation and sources; only visible confirmed totals by currency. PostgreSQL test_m03_trip_and_expense_references 1/1 including failed save and retry, 19/19 selected M03/M05, unit 375/375, requirements 18/18, authenticated desktop/mobile 32/32 on ourspace_m03_1798174810220. Typecheck, scoped ESLint and build pass. Self-reviewed AC63,70–72.
<!-- SECTION:NOTES:END -->

