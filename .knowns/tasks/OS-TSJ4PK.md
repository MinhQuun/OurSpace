---
id: OS-TSJ4PK
title: Stage04 — Enable album membership HTTP commands
status: done
priority: medium
labels: []
createdAt: '2026-11-29T07:13:04.576Z'
updatedAt: '2026-11-29T07:14:53.455Z'
completedAt: '2026-11-29T07:14:53.455Z'
timeSpent: 0
---
# Stage04 — Enable album membership HTTP commands

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.85: missing add/remove request policies and EXECUTE grants prevent inherited HTTP membership endpoints; enable with explicit grants and actual retry/noncascade/privacy tests.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Local runtime can execute add/remove with bounded request policies.
- [x] #2 HTTP retries and re-add work; removing membership preserves media and other album.
- [x] #3 Foreign actor denied and malformed request rejected; tests and push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Migration0126 extends budget allowlist; provision only two function grants/policies. Test real HTTP add/retry/remove/retry/re-add across two albums and noncascade behavior.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration/provision/lint/typecheck PASS; real HTTP retries/noncascade/private denial/re-add PASS12.8s. Existing production build unchanged; local runtime grants/policies are tested.

Pushedc57287a5449458eb94efe4eb93dd1d7efe4a9d83; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

