---
id: OS-VM9ZBW
title: Stage04 - Private image preview HTTP endpoint
status: done
priority: medium
labels: []
createdAt: '2026-11-26T14:40:27.401Z'
updatedAt: '2026-11-26T15:01:41.973Z'
completedAt: '2026-11-26T15:01:41.973Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Private image preview HTTP endpoint

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authenticated GET serves bounded WebP by media ID with no-store/same-origin headers, no storage URL, and dedicated request budget.
- [x] #2 Real Next tests decode preview and deny foreign/session/origin/range/query access without leaking source bytes.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Domain preview handler adapted from binary handler; runtime mandatory preview edge config; route media/preview/[mediaId]; HTTP tests over actual uploaded image.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Preview HTTP implemented/tested: lint/typecheck/build/migration PASS, real Supabase Storage Next HTTP1/1 PASS9.2s. Local commit46d4cec exists but push rejected non-fast-forward. Fetched origin/master a314cb2 with c48d2f3,7209752,a314cb2; overlapping preview endpoint at query route vs local path route and differing runtime config. No merge/rebase/reset performed. Await user confirmation other writer stopped and exception to Goal fast-forward-only allowing normal merge; preserve both histories.

Merge 59d6eb8 and test correction 46170d684badc0bbaf3723dfbde243a1963e06a6 pushed and remote verified. User confirmed exclusive Codex handoff. Lint/typecheck PASS, real HTTP 1/1 PASS11.3s.
<!-- SECTION:NOTES:END -->

