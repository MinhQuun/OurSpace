---
id: OS-2BA51M
title: Stage04 — Albums Library cards and navigation
status: done
priority: medium
labels: []
createdAt: '2026-12-01T00:16:00.848Z'
updatedAt: '2026-12-01T03:47:05.016Z'
completedAt: '2026-12-01T03:47:05.016Z'
timeSpent: 0
---
# Stage04 — Albums Library cards and navigation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.110: gallery-integrated library panel with All/My/Shared, title search, sorting, paging, authorized covers and open action respecting unsaved album edits.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Library displays authorized cards with badges, covers, scopes, search, sort and load more.
- [x] #2 Opening album selects existing gallery detail; unsaved edits lock open action.
- [x] #3 Visibility/revalidation clears stale cards; desktop/mobile real API test covers paging/search/open.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add isolated client AlbumLibrary panel toggled in gallery, use abortable requests and visibility refresh, existing unsaved-edit lock. Reuse album create and detail rather than duplicate workflows. Test53 synthetic albums via real API on desktop/mobile then checks/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Commit3a4e56b5b4c9a56219b04a5fbb107434856fe82b pushed and origin/master SHA verified. Lint/typecheck/build PASS. Fixed duplicate sibling key found by initial E2E. Final4-test desktop/mobile library+metadata run .last-run.json passed no failedTests; handle expired after observed desktop library pass. Shared-cover browser coverage remains follow-up. Secrets/diff clean.
<!-- SECTION:NOTES:END -->

