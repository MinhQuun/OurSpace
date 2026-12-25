---
id: OS-EB59PT
title: Stage08.02 — M04 Two-account collaboration, conflicts, revoke and network retry
status: todo
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:42.265Z'
updatedAt: '2026-12-25T14:49:42.265Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-23,AC-M04-24,AC-M04-58,AC-M04-61,AC-M04-67
---
# Stage08.02 — M04 Two-account collaboration, conflicts, revoke and network retry

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-06. D18,D21. AC-M04-23..24,58,61,67. UC-M04-20.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Independent additions, field-level merge, consistent reorder convergence, and explicit 409 conflict resolution for competing same-field edits.
- [ ] #2 Mid-session editor revocation blocks writes immediately; network failure retains draft and commandId with no false Saved state and safe idempotent retry.
<!-- AC:END -->

