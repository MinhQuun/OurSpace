---
id: OS-GHJHP3
title: Stage04 — Group gallery items by upload date
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - timeline
createdAt: '2026-12-01T12:27:38.733Z'
updatedAt: '2026-12-01T12:39:21.748Z'
completedAt: '2026-12-01T12:38:59.318Z'
timeSpent: 0
fulfills:
  - P0-M02-02
  - BRD M02 ML-02
---
# Stage04 — Group gallery items by upload date

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the BRD ML-02 timeline grouping slice in the M02 Gallery. Scope only grouping of the currently selected uploaded-date timeline into day/month/year sections in the account timezone; preserve existing ACL-filtered server pagination and all active filters. Do not fabricate dates or alter media ordering. Acceptance Criteria:
- User can select Day, Month, or Year grouping; Day is the default and controls work on desktop/mobile.
- Group labels use the account timezone, remain stable across pagination, and do not duplicate adjacent group headings when more media is loaded.
- Grouping is presentation-only and does not alter filter scope, cursor scope, ACL, or ordering.
- UI keeps accessible headings and existing card/viewer/album actions.
- Add browser coverage for all three grouping levels, timezone boundary behavior, pagination, and desktop/mobile.
- Lint, typecheck, relevant tests, build, report, commit and push pass.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation pushed in d7924e0 (`feat(m02): group gallery by upload timeline`); exact remote SHA verification pending. Validation: lint/typecheck/build PASS; Vitest 10 files/42 tests PASS; requirements 11/11 PASS; desktop/mobile Playwright 2/2 PASS with 51-result pagination and UTC+07 date/year boundary; `git diff --check` PASS. The Windows Playwright-managed Next.js child required explicit termination after both assertions completed, after which Playwright exited 0.

Exact remote verification succeeded: origin/master resolved to d7924e08727b014d9d6fbdc6c6a337b7beb6bee7.
<!-- SECTION:NOTES:END -->

