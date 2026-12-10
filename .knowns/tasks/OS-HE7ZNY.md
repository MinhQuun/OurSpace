---
id: OS-HE7ZNY
title: Stage05.64f — Compare a publication with the current draft
status: in-review
priority: medium
labels: []
createdAt: '2026-12-09T14:10:15.549Z'
updatedAt: '2026-12-09T14:12:49.338Z'
timeSpent: 121
---
# Stage05.64f — Compare a publication with the current draft

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 PB-11 / UC-M01-12. Compare historical content with the current authorized draft before controlled restoration.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner can compare the publication against freshly loaded Draft metadata and pages.
- [x] #2 Show only authorized data and handle current-detail failures without presenting an empty draft as a comparison.
- [x] #3 Verify changed, added and omitted pages and return to publication preview on desktop/mobile.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add on-demand comparison using the authenticated current detail read and snapshot preview. Show page additions, omissions and changes. Cover desktop/mobile and permission failures.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Desktop/mobile PB-11 regression passed 2/2 against fresh PostgreSQL and production build. It proves old and new text, added/omitted pages, metadata change, navigation, and denial of the current read. Lint, typecheck, 227 unit tests, 18 requirements checks and build passed.
<!-- SECTION:NOTES:END -->

