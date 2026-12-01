---
id: OS-APZP0W
title: Stage04 — Album metadata editing UI
status: done
priority: medium
labels: []
createdAt: '2026-11-30T06:40:03.317Z'
updatedAt: '2026-11-30T06:45:54.209Z'
completedAt: '2026-11-30T06:45:54.209Z'
timeSpent: 0
---
# Stage04 — Album metadata editing UI

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.97: selected album title/description panel with current ACL, immutable retry and stale-version recovery, desktop/mobile real browser checks.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Selected readable album shows editable title/description only for current editor; revalidation masks stale private content.
- [x] #2 Save uses versioned PATCH; lost response retries exact command,409 requires explicit reload/review.
- [x] #3 Draft blocks album switch/create/clear and warns navigation; real desktop/mobile tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add selected-album metadata panel with abortable reads, visibility masking, dirty guard and frozen pending command. Integrate Gallery locked controls and title refresh. Test real album updates/lost-response/conflict/revocation on desktop/mobile, then checks/commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Lint/typecheck/build PASS; edit desktop/mobile2/2 PASS9.3s, creation/membership regression4/4 PASS35.7s. Draft captures original version despite revalidation; exact retry and conflict explicit reload verified. Mounted-memory only; full album workflows incomplete.

PUSHED dbf5f1be741f9b156b6b4923292b3c4f5eb6b272; origin/master exact SHA verified.
<!-- SECTION:NOTES:END -->

