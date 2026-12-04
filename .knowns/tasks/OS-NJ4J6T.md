---
id: OS-NJ4J6T
title: Fix Vitest aliases after source refactor
status: done
priority: high
labels:
  - ci
  - vitest
  - imports
createdAt: '2026-12-04T02:12:25.541Z'
updatedAt: '2026-12-04T02:14:06.230Z'
completedAt: '2026-12-04T02:14:06.230Z'
timeSpent: 0
---
# Fix Vitest aliases after source refactor

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
The refactor changed cross-folder imports to the TypeScript `@/` alias. CI tests fail because Vitest configs do not map that alias from tsconfig.json.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect Next's local project structure guide and all Vitest configs. Reproduce with the default test command, configure the existing `@/*` alias in each Vitest config used by project tests, then rerun relevant tests and typecheck.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Added the existing tsconfig `@/*` mapping to Vite `resolve.alias` in the default Vitest config and every specialized Vitest config, preserving existing `server-only` aliases. Reproduced the original failure (12 suites failed on unresolved `@/...` imports). After the fix: npm test passed 27 files/117 tests, npm run test:database passed 8/8, npm run typecheck passed, npm run lint passed, git diff --check passed.
<!-- SECTION:NOTES:END -->

