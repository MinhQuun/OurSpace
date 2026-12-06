---
id: OS-W329PJ
title: Stage05.19 — M01 Published Reader Page navigation
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - published-reader
  - mobile
  - authorization
createdAt: '2026-12-06T06:39:33.750Z'
updatedAt: '2026-12-06T06:53:09.872Z'
timeSpent: 804
---
# Stage05.19 — M01 Published Reader Page navigation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete the role-aware Reader P0 path: readers of a Published snapshot must be able to move among the Pages currently returned by the authorized snapshot projection and see each Page's text and readable M02 media. Add responsive previous/next and direct page selection that cannot reveal Draft or ACL-filtered Page metadata. Preserve existing Editor Page Manager behavior and Published immutability.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Read-only users with current Published access can directly choose any Page in the server-projected Published snapshot and the selected title/text/media render from that same authorized Page.
- [ ] #2 The navigation lists only Page metadata in the authorized snapshot projection, clearly marks the current Page, and does not create or modify a Draft or Publication.
- [ ] #3 Fresh authenticated desktop and mobile browser tests as a Viewer navigate between multiple Published Pages, verify each Page content, and confirm hidden/private Pages are not exposed through the navigation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Add responsive accessible navigation for read-only Published Reader users using only `book.pages` from the authorized detail projection. 2. Bind selection to the existing Page display and M02 ACL-checked media component. 3. Extend the two-account Photobook E2E for Viewer navigation and ACL filtering on desktop/mobile. 4. Run lint/typecheck/unit/build and fresh PostgreSQL E2E, then commit/push source and report separately.
<!-- SECTION:PLAN:END -->

