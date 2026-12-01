---
id: OS-0Y6HP5
title: Stage04 - Shared metadata editor browser lifecycle
status: done
priority: medium
labels: []
createdAt: '2026-11-26T23:58:53.013Z'
updatedAt: '2026-11-27T00:00:07.685Z'
completedAt: '2026-11-27T00:00:07.685Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Shared metadata editor browser lifecycle

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Actual two-account desktop/mobile browser tests for private exclusion, viewer read-only, editor save in active Space, revoked grant and frozen Space write denial.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Unshared private media absent for partner; Viewer can read but sees no edit form.
- [x] #2 Editor modifies actual media with active Space; revoke/freeze while form open denies subsequent write and leaves stored metadata unchanged.
- [x] #3 Desktop/mobile real backend tests and lint/typecheck pass; test suite includes lifecycle regression.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
New browser scenario with two synthetic accounts/live sessions, actual uploaded PNG and real resource grants. Test viewer/editor/revocation/freeze; cleanup bytes and revoke sessions. Reuse existing production build because application code unchanged.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
314462c52ad4a782b8058dca179ef207d54f00c7 pushed; remote SHA equal. Lint/typecheck PASS; actual desktop/mobile2/2PASS19.4s private exclusion/viewer no form/editor active save/revoke+freeze denial unchangedDB. Synthetic users but real upload/Storage/PG/Next.
<!-- SECTION:NOTES:END -->

