---
id: OS-T7MYXT
title: Stage04 - Authorized media preview source binding
status: done
priority: medium
labels: []
createdAt: '2026-11-26T10:28:31.466Z'
updatedAt: '2026-11-26T10:29:55.207Z'
completedAt: '2026-11-26T10:29:55.207Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Authorized media preview source binding

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Preview source lookup accepts logical media ID, applies its ACL and supported image MIME, and resolves originals or independent copies without fallback to original permissions.
- [x] #2 Real DB tests verify private isolation, copy survival, source trash, grant/session revocation and unsupported media denial.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Minimal security-definer server-only binding query; reuse immutable binary source and logical ACL; preview decoding/HTTP next.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
PostgreSQL lifecycle test PASS15.201s; lint/typecheck PASS. Private/unsupported denied, copy survives original trash, revoked grant/session denied. Commitaa192b706bab8e3a21192bfe78b5b0bb707f1068 pushed; remote master verified. Next bounded preview processing/HTTP; no preview bytes delivered yet.
<!-- SECTION:NOTES:END -->

