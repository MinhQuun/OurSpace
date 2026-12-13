---
id: OS-VZJ8T8
title: Stage05.63e — fence Photobook element lock and visibility writes with leases
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - object-lease
  - element-state
  - e2e
createdAt: '2026-12-09T06:25:48.487Z'
updatedAt: '2026-12-12T09:11:10.546Z'
completedAt: '2026-12-12T09:11:10.546Z'
timeSpent: 415
parent: OS-0R24VX
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.4
---
# Stage05.63e — fence Photobook element lock and visibility writes with leases

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Require the authenticated session's live Page/element lease before persisting layer lock/visibility state. Thread the lease through toggle, history and retry paths; preserve drafts and exact command receipts.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The lease-token state wrapper binds the active actor/session/Page/element, denies missing/wrong leases, revokes runtime access to the legacy function, and preserves exact receipt replay after release.
- [x] #2 Visibility/lock toggles and undo/redo acquire, renew and release an element lease; busy/denied paths preserve the pending state draft.
- [x] #3 Fresh PostgreSQL integration verifies the new runtime ACL, missing/wrong lease denial, a valid state write, released-lease receipt replay, version conflict, and command/audit/outbox records.
- [x] #4 Lint, typecheck, service/lease unit tests, requirements, production build, and focused desktop/mobile same-element conflict E2E pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect the state mutation UI, service, route and migration contracts plus lease client behavior. Add a lease-token SECURITY DEFINER wrapper that revokes runtime access to the old function and preserves exact accepted-command replay. Acquire/renew/release around lock and visibility toggles, including undo/redo retries. Add fresh PostgreSQL ACL and denial/allowance tests plus desktop/mobile same-element conflict coverage. Run lint, typecheck, focused tests, requirements, build and E2E on an isolated current-schema database; inspect diff/secrets, commit with Stage/Related body, push and verify.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented migration 0238 plus service digest forwarding and UI/history lease handling. Verification: fresh PostgreSQL state lease integration 1/1; Photobook service+lease unit tests 32/32; npm run lint, npm run typecheck, npm run test:requirements 18/18, Python compile and npm run build (108 routes) passed. Isolated current-schema two-session Playwright regression passed desktop/mobile 2/2 for concurrent style and lock/visibility writes; the competing editor acquired 409 and issued no state PATCH. The first E2E attempt exposed an ambiguous accessible selector (image and text groups); scoped the selector to the text group and reran successfully. Disposable DB removed. No production services/data used. Awaiting CI and independent review; CI remains paused under user-authorized setting.

Individual acceptance 2026-12-12. AC1/3: inspected 0238/0240 state wrapper and test_m01_photobook_element_state_requires_live_element_lease: same-session lease, denied unfenced runtime call/wrong token, valid lock+hide, zero remaining lease, same-command replay afterrelease and one receipt/audit/outbox. AC2: submitElementState and history acquire/renew/release; existing two-account E2E proves competing lease409 with no state PATCH; response-loss test compares identical command fields/newtoken and version+1. AC4: full f1fec2a PostgreSQL104/104 and full M01desktop/mobile22/22 passed; lint/typecheck/unit/build passed and prior CI690 success. Existing independent source review covers this mutation family. Scoped task accepted; later AC25/28 and final-source CI remain separate open stage requirements.
<!-- SECTION:NOTES:END -->

