---
id: OS-JNRH5D
title: Refactor OurSpace source folders to domain names
status: in-progress
priority: high
labels:
  - refactor
  - architecture
  - documentation
createdAt: '2026-12-03T14:51:45.478Z'
updatedAt: '2026-12-03T14:51:45.478Z'
timeSpent: 0
---
# Refactor OurSpace source folders to domain names

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Replace opaque module directory names such as src/modules/m01, m02 and m10 with domain-oriented names; shorten deep route imports using the @/* alias; update the goal/run-all Markdown with a clear folder map and naming convention. Preserve existing in-progress user changes.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Module directories use names that communicate their responsibility without requiring readers to decode M01/M02/M10.
- [ ] #2 Deep app route imports use the project alias where that improves readability and removes fragile relative traversal.
- [ ] #3 Goal document explains the meaning and folder mapping for product modules, and no longer directs readers to opaque implementation paths.
- [ ] #4 Existing in-progress work and all import references remain intact.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Map current numbered module folders and all imports/references. 2. Read relevant Next.js 16.4.6 docs and repository review context. 3. Rename folders to clear domain names and update imports/config as needed without overwriting existing edits. 4. Update Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md with the naming rationale, module mapping, and import alias guidance. 5. Inspect diff and run non-test structural checks; preserve any unrelated changes.
<!-- SECTION:PLAN:END -->

