---
id: OS-0R24VX
title: Stage05.63 — require element leases for every canvas object mutation
status: in-progress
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
updatedAt: '2026-12-09T05:06:57.569Z'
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
- [ ] #1 Existing element mutations are enumerated and each server/database boundary requires an active lease for the same authenticated session, page, element, and token.
- [ ] #2 Token forwarding and release are wired for the user-facing text, typography, style, transform, crop, and state edits; retries preserve command idempotency and unsaved drafts.
- [ ] #3 Fresh PostgreSQL tests reject absent/wrong/released/expired/revoked leases for representative mutation types and allow valid leased writes.
- [ ] #4 Lint, typecheck, unit/requirements tests, build, and focused desktop/mobile same-element conflict coverage pass before commit and push.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect existing lease SQL and all element mutation service/API/UI paths. Define a consistent database wrapper that serializes on the existing lease row and calls each established command implementation. Add explicit lease tokens to service inputs and UI mutation paths, keeping Page-level commands out of object leases. Extend fresh PostgreSQL ACL/conflict coverage and desktop/mobile regressions, run the full required gates, then commit and push the verified slice.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-09: Stage 05.62 is pushed. This follow-up extends its object lease boundary to non-layout mutations; code changes not started.
<!-- SECTION:NOTES:END -->

