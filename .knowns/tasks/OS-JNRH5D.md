---
id: OS-JNRH5D
title: Refactor OurSpace source folders to domain names
status: done
priority: high
labels:
  - refactor
  - architecture
  - documentation
createdAt: '2026-12-03T14:51:45.478Z'
updatedAt: '2026-12-04T01:18:14.904Z'
completedAt: '2026-12-04T01:14:57.460Z'
timeSpent: 0
---
# Refactor OurSpace source folders to domain names

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Replace opaque module directory names such as src/modules/m01, m02 and m10 with domain-oriented names; shorten deep route imports using the @/* alias; update the goal/run-all Markdown with a clear folder map and naming convention. Preserve existing in-progress user changes.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Module directories use names that communicate their responsibility without requiring readers to decode M01/M02/M10.
- [x] #2 Deep app route imports use the project alias where that improves readability and removes fragile relative traversal.
- [x] #3 Goal document explains the meaning and folder mapping for product modules, and no longer directs readers to opaque implementation paths.
- [x] #4 Existing in-progress work and all import references remain intact.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Map current numbered module folders and all imports/references. 2. Read relevant Next.js 16.4.6 docs and repository review context. 3. Rename folders to clear domain names and update imports/config as needed without overwriting existing edits. 4. Update Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md with the naming rationale, module mapping, and import alias guidance. 5. Inspect diff and run non-test structural checks; preserve any unrelated changes.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Completed the domain folder rename, updated source/e2e/integration/script imports and deep App Router imports to the existing alias, added formatting and folder/import rules plus repo links, and updated the goal/build report. `npm run lint`, `npm run typecheck`, and `git diff --check` passed; test suites were not run.

Follow-up on 2026-12-04: translated the full code-rules document into Vietnamese and expanded the approved folder map to all modules M01–M10. Updated the Goal map and Build Report reference; no empty folders were created for unimplemented modules.
<!-- SECTION:NOTES:END -->

