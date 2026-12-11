---
id: OS-3TJ4X5
title: Stage05.63h — keep Photobook editor E2E within request budgets
status: in-review
priority: high
labels:
  - stage05
  - m01
  - p0
  - e2e
  - request-budget
  - desktop
  - mobile
createdAt: '2026-12-09T09:11:27.718Z'
updatedAt: '2026-12-11T03:48:21.276Z'
timeSpent: 252
parent: OS-0R24VX
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.4
order: 8
---
# Stage05.63h — keep Photobook editor E2E within request budgets

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
The comprehensive M01 desktop/mobile browser scenario exceeds the approved 120-per-minute photobook_edit budget before later P0 actions, so subsequent page-access and media unlink requests fail with legitimate HTTP 429 responses. Keep the production budget unchanged and isolate later synthetic test phases into a fresh budget window so the end-to-end workflow can verify the feature set.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The E2E fixture advances only the synthetic account's photobook_edit rate-limit window at independent later workflow checkpoints; it does not alter approved production rate-limit policies or implementation.
- [x] #2 The full editor P0 scenario completes on desktop and mobile, including object delete/undo/redo, page access restore, media unlink, permission filtering and PDF behavior.
- [x] #3 Dedicated HTTP rate-limit tests still verify photobook_edit returns 429 at the configured limit; lint, typecheck, unit, requirements and build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect the exact E2E failure bodies and configured policy. Add a test-only helper that advances the synthetic actor's budget window between independent sections of the long full-editor workflow, without changing policies or request budget behavior. Run the comprehensive editor scenario on a fresh migrated PostgreSQL database in desktop and mobile, then focused regression and project verification. Commit/push separately with Stage and Related metadata.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
The first fresh-database run reached and passed canvas delete/undo/redo on both projects, then failed at separate later edits with 429. Photobook edit policy is 120 requests per 60 seconds; this is a long automated scenario, so the test should cross a synthetic fresh budget window at a section boundary, while the production policy remains unchanged.

Implementation and verification completed. E2E helper expires only the synthetic account's window at later phase checkpoints; product limit unchanged. Full focused desktop/mobile workflow passed 2/2. Lint, typecheck, unit (45 files/225 tests), requirements (18/18), and build (108 routes) passed. Dedicated photobook HTTP budget tests are included in the unit suite. Synthetic test database dropped after the run. Awaiting review; Stage 05 remains in progress.

2026-12-11 continuation: the full M01 directory passed 22/22 with local Storage and a disclosed synthetic-DB budget override. A fresh database run with default policies then reproduced HTTP 429 at Page duplication before the existing later budget checkpoints (desktop photobook.spec.ts, expected 201). Added the existing synthetic account-only photobook_edit budget-window helper before this separate Page Manager phase; production limits are unchanged. Default-policy regression rerun pending. Keep in-review; the overridden run does not establish this task's default-policy acceptance.

2026-12-11 verified: moved the synthetic photobook_edit budget-window boundary before the Page Manager phase (before blank Page creation, not merely duplication). Full authenticated e2e/photobooks directory passed 22/22, desktop 11/11 and Pixel 7 mobile 11/11, on newly created ourspace_stage05_m01qa_20261211 with default policies and local Storage. No policy override in this final run. The earlier default-policy run was 20/22; desktop duplication returned 429 and mobile dirty-navigation warning did not appear. Both scenarios pass after the phase boundary. Lint, typecheck, unit 247/247, requirements 18/18 and build 111 routes pass; PostgreSQL suite is still running. Status remains in-review pending independent review/CI.
<!-- SECTION:NOTES:END -->

