---
id: OS-TV51ZC
title: Stage05.47 — M01 authorized two-page Reader spread
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - reader
  - authorization
createdAt: '2026-12-08T12:28:58.158Z'
updatedAt: '2026-12-08T12:36:38.342Z'
completedAt: '2026-12-08T12:36:38.342Z'
timeSpent: 0
---
# Stage05.47 — M01 authorized two-page Reader spread

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement PB-04 desktop/tablet two-page spread from the server-authorized Published Reader Page list with single-page compact fallback and explicit layout choice, retaining current-page navigation and M10 privacy boundaries.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Wide Published Reader shows two authorized Pages side by side with current Page clearly identified and usable adjacent Page; a Page absent from the authorized projection never appears.
- [x] #2 Reader offers Auto / Single / Spread; compact screens always show one Page and preserve existing zoom/swipe behavior.
- [x] #3 Page navigation, page indicator, PDF and privacy filtering remain consistent with the authorized Page list.
- [x] #4 Authenticated desktop/mobile two-account regression, lint, typecheck and build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Track wide viewport and Reader layout choice in PhotobookDetail. Render active Page in the existing region and one adjacent authorized Page in a sibling region inside a responsive spread grid; keep active-only test marker and expose adjacent Page selection. Extend two-account E2E for wide spread, private exclusion, explicit single mode and mobile fallback. Validate, audit diff, commit/push source and report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented responsive Published Reader two-page spread using only the server-authorized Page array; active and adjacent Page render in sibling regions and the adjacent Page can be selected. Auto/single/spread controls restrict spread to wide viewports; mobile stays single. Verified npm run lint, npm run typecheck, npm run build (108 routes), authenticated desktop/mobile two-account Photobook journey 2/2 (37.0s), including adjacent Page geometry/content, private Page omission, mode switching, adjacent selection and mobile fallback. Final subsequent source edits only adjusted JSX/CSS formatting.
<!-- SECTION:NOTES:END -->

