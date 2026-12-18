---
id: OS-0R24VX
title: Stage05.63 — require element leases for every canvas object mutation
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - canvas
  - object-lease
  - authorization
createdAt: '2026-12-09T04:54:57.083Z'
updatedAt: '2026-12-12T23:07:19.846Z'
completedAt: '2026-12-12T23:07:19.846Z'
timeSpent: 197
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.4
---
# Stage05.63 — require element leases for every canvas object mutation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Apply the session-bound per-object lease invariant to all persisted canvas object mutations beyond geometry, including text, typography, style, transform, crop, and element state, so a competing editor cannot silently overwrite another session’s changes to the same element. Preserve separate Page-level operations and same-user retry receipts.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Existing element mutations are enumerated and each server/database boundary requires an active lease for the same authenticated session, page, element, and token.
- [x] #2 Token forwarding and release are wired for the user-facing text, typography, style, transform, crop, and state edits; retries preserve command idempotency and unsaved drafts.
- [x] #3 Fresh PostgreSQL tests reject absent/wrong/released/expired/revoked leases for representative mutation types and allow valid leased writes.
- [x] #4 Lint, typecheck, unit/requirements tests, build, and focused desktop/mobile same-element conflict coverage pass before commit and push.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect existing lease SQL and all element mutation service/API/UI paths. Define a consistent database wrapper that serializes on the existing lease row and calls each established command implementation. Add explicit lease tokens to service inputs and UI mutation paths, keeping Page-level commands out of object leases. Extend fresh PostgreSQL ACL/conflict coverage and desktop/mobile regressions, run the full required gates, then commit and push the verified slice.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-09: Stage 05.62 is pushed. This follow-up extends its object lease boundary to non-layout mutations; code changes not started.

Reconciled the parent acceptance against all Stage05.63a-g child changes plus 05.63h E2E fix. Each persisted canvas element mutation path is lease-fenced at database boundaries; text, typography, style, transform, crop, layout, state, delete and restore token flows are covered with stable retry behavior. Fresh PostgreSQL lease integration was previously green (full suite 96/96 plus focused lease cases). This checkpoint reran lint, typecheck, unit 225/225, requirements 18/18, build 108 routes, and the full editor desktop/mobile E2E 2/2. The competing-editor drag conflict test also passed desktop/mobile in the immediately preceding slice. All parent ACs are now checked; moved to in-review pending independent review.

Final parent acceptance against all4criteria and8children: existing layout/text/typography/shape-style/transform/crop/state/delete/restore paths enumerated and each persistedmutation is session/Page/element/token leasefenced; Page-levelcreation remainsseparate. All8childtasks nowdonewithindividualevidence. Tokenforwarding, liveleases, stableambiguousRetry and independentdraft/historypreservation reviewed; CI693 fullPostgreSQL negatives and freshdesktop/mobileM01 24/24 passon99224cd. Independent reviewer confirmed original29taskrecords and leasefindings against exactsourceCI. Allparentcriteria fulfilled forrecordedmutationpaths. New imageproperties/clipboard and otherbroaderP0gaps are separateunfinishedtasks, so Stage05notDONE.
<!-- SECTION:NOTES:END -->

