---
id: OS-K2QJN7
title: Stage04 — Integrate M02 Asset Picker with Photobook Page media placement
status: done
priority: high
labels:
  - stage04
  - m02
  - m01
  - p0
  - asset-picker
  - usage-links
  - authorization
createdAt: '2026-12-05T08:43:13.097Z'
updatedAt: '2026-12-05T15:29:50.053Z'
completedAt: '2026-12-05T15:29:50.053Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M02-41
  - AC-M02-42
  - PB-09
---
# Stage04 — Integrate M02 Asset Picker with Photobook Page media placement

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Wire the approved M02 ACL-filtered picker and durable usage-link API into M01 Photobook Page editing. Preserve M02 source ownership and M01 page/layout ownership; an image element must reference the selected Media Asset/Variant instead of reuploading/copying it. Maintain current source/page authorization through placement and subsequent reads, including private-to-shared confirmation/copy rules from the approved M01/M02 contracts.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An authenticated Owner/Editor can open the M02 picker from a Photobook Page editor on desktop and mobile and see only current ACL-readable assets and ready variants, with accessible empty/loading/error states.
- [x] #2 Selecting a source creates or updates a Page image element with stable Media/Variant identifiers and a durable idempotent M02 usage link; it does not upload or clone the source binary, and page revisions/conflicts preserve existing M01 behavior.
- [x] #3 Private source media cannot silently enter a shared Page: the approved keep-private/share/copy flow is honored, and Viewer/Commenter/revoked users cannot mutate placement.
- [x] #4 Every subsequent editor/view request rechecks current source and Page ACL/lifecycle; revoke, trash, deletion, or unavailable variant prevents stale image bytes from being exposed and yields the approved placeholder/alert behavior. Unlinking a Page image revokes only that placement reference.
- [x] #5 Fresh PostgreSQL and authenticated desktop/mobile Playwright tests cover picker ACL filtering, placement, retry without duplication, independent unlink, source revocation/trash, shared-page privacy, and reload persistence; lint, typecheck, unit, requirements, build, and relevant integration checks pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Re-read approved M01 Page/editor element and publication/privacy contracts plus M02 section 11.1/AC-M02-41/42 and current 0194/0196 usage APIs. 2. Inspect current Photobook editor element schema and route/service boundaries; identify the smallest approved photo-element representation without altering business decisions. 3. Implement an authenticated, accessible responsive picker flow using M02 picker metadata and create the usage link in the same Page placement command path, preserving version/idempotency semantics. 4. Resolve shared Page/private source behavior using only the already-approved explicit choice/copy contract; no implicit public exposure. 5. Add service/fresh PostgreSQL/desktop-mobile Playwright coverage for current ACL/lifecycle, retries, unlink, and reload. 6. Run lint/typecheck/unit/requirements/build/integration/E2E, inspect staged files for secrets, commit and push this task-sized change to master, then update Build Report and task evidence.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented the responsive M02 ACL-filtered picker and atomic Page image placement in 4dc534c795bc28e0227d990765d7aa2464a2b700. Completed independent M01 Page image unlink and exact M02 usage revoke in child task OS-M6MYQQ, pushed as bbd7157ac653886346150b7ed994e5ef1bd3cd05. Current-ACL source/variant endpoints and original/source retention are preserved. Parent remains open because the editor still lacks an in-context keep/share/copy decision for private source media and rendered revoke/trash/unavailable placeholder behavior needs additional reload evidence; REV-0015 reviewer-owned production scheduling/monitor evidence also remains open for Stage 04.

Completed explicit private-media flow and authorization/revocation evidence with child task OS-6R6SHC. Fresh isolated PostgreSQL regression and authenticated desktop/mobile E2E passed; full lint/typecheck/unit/requirements/build passed. Parent M01/M02 Photobook picker integration is complete. Stage04 itself remains open for separately tracked Gallery and reviewer-owned REV-0015 production schedule/monitor evidence; no production runtime was configured.
<!-- SECTION:NOTES:END -->

