---
id: OS-D5C7NP
title: 'Stage05.5 — M01 Create form: approved text policy and whitespace feedback'
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - validation
createdAt: '2026-12-03T09:01:33.011Z'
updatedAt: '2026-12-05T07:59:45.086Z'
completedAt: '2026-12-05T07:59:45.086Z'
timeSpent: 0
parent: OS-P6KX1A
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 AC-01
  - M01 AC-02
  - AC-68
---
# Stage05.5 — M01 Create form: approved text policy and whitespace feedback

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Resolve the M01 Create form findings without introducing unapproved field-length limits. Remove ad hoc client maxLength caps and keep validation consistent with the current server/database policy. A whitespace-only title must show accessible inline feedback, prevent POST, and clear feedback after valid input. Keep long valid title/description values intact through the real Create flow.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The Create title and optional description have no unapproved client maxLength cap; long values permitted by the current service and database remain intact.
- [x] #2 Whitespace-only title shows clear accessible validation, does not send a create request, and valid input clears the feedback.
- [x] #3 Desktop and mobile regression covers long valid title/description persistence and whitespace rejection through the real Create UI.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect current Create form, service validation, and existing desktop/mobile E2E against REV-0016/0019.
2. Remove only the unapproved client length caps; preserve existing server/database validation and the existing request-size guard.
3. Make whitespace-only title state visible and accessible, prevent POST, and clear the message on valid input.
4. Assert long title/description values survive UI submission and are stored unchanged; run lint, typecheck, unit, requirements, production build, and fresh DB/E2E checks.
5. Review the exact diff for secrets/scope, commit this task separately, push, verify CI, and record evidence in Build Report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Based on latest full reread of reviewer-owned REV-0016 and REV-0019. Do not change Docs/04 findings; reconcile evidence in Build Report only.

Static inspection found the previously reported UI behavior has already changed on current master: Create inputs have no maxLength attributes, long values are sent intact, and whitespace-only title produces an accessible alert and prevents POST. Added explicit DOM `maxLength === -1` regression assertions to the existing long-value desktop/mobile E2E. Runtime browser confirmation is pending CI; local database E2E cannot use the legacy checksum-mismatched DB.

CI run 47070944339 reached the dedicated Photobook E2E after all earlier quality/database gates passed, then found a PostgreSQL test-fixture error: the text parameter used inside `jsonb_build_object` was untyped. Both desktop/mobile cases failed at fixture setup before exercising the editor. Added an explicit `::text` cast to the fixture parameter; lint, typecheck and Vitest pass after the correction. A new CI run is required for browser confirmation.

Run 47072652438 passed the dedicated `Run Photobook privacy and responsive E2E` step on the clean CI database: desktop and mobile both passed. The case asserts the title and description DOM maxLength are unset, whitespace title shows an accessible error with zero POSTs, valid input clears the message, long title/description values are persisted unchanged, and later privacy/editor checks pass. Full workflow is still finishing auth steps; do not claim overall CI complete until its final conclusion.

Final CI verification: Quality gates run 47072652438 completed successfully. Dedicated Photobook privacy/responsive E2E passed on desktop and mobile; both DOM maxLength assertions, whitespace-title accessible feedback/no POST, cleared feedback for valid input, and long title/description persistence passed. This task adds a regression guard because current implementation already had the approved behavior.



2026-12-04 independent browser verification: `e2e/photobook-ui.spec.ts` passed on a freshly migrated, seeded, randomized disposable PostgreSQL database after provisioning the documented runtime allowlist. Desktop and Pixel 7 projects both passed (2/2, 8.1s); the test asserts whitespace-only input shows accessible feedback and sends zero POSTs, then accepts and persists long title/description values. The existing local `ourspace` DB could not run pending migrations due its previously recorded legacy migration-checksum drift, so it was left untouched. Reviewer-owned REV-0019/REV-0020 statuses were not changed.

Closed after exact-source CI. Current Create UI has no unapproved maxLength; whitespace-only input announces accessible feedback and sends no request; valid input clears the error, and long title/description persist unchanged on desktop and mobile. Local disposable PostgreSQL Playwright passed 2/2. These checks are covered at verified source HEAD 77b2ef8 by GitHub Quality run 496 (47495572501), which passed all 34 workflow steps including the dedicated Photobook desktop/mobile E2E, full DB/runtime/Storage/database, audit/build and auth suites.
<!-- SECTION:NOTES:END -->

