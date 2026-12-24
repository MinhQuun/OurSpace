---
id: OS-JSZ1W5
title: Stage06.40 — M05 Anniversary write authorization and safe replay
status: done
priority: high
labels:
  - stage06
  - M05
createdAt: '2026-12-24T07:15:47.104Z'
updatedAt: '2026-12-24T07:30:13.534Z'
completedAt: '2026-12-24T07:30:13.534Z'
timeSpent: 0
---
# Stage06.40 — M05 Anniversary write authorization and safe replay

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
REV-0054 on ad027f76. Revalidate authorization before edit/replay and reject invalid timezones. D08, AC-M05-28..31.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Lock active session/account before Anniversary creation and edits, verify live space, resource and editor grant before write or replay. Deny after revoke and during disconnect or freeze.
- [x] #2 Retry returns the original revision after later edits, without duplicate audit or outbox effects. Cover invalid zone as client input and future date clamp.
- [x] #3 Run PostgreSQL, authenticated and service regressions and independent recheck.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add migration 0324 preserving signatures and grants. Validate zone separately, exercise deny/replay in existing DB fixture and recheck final gates.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
06.40 on ad027f76 base. Reviewer capsule_review accepted lock order, current grant and final clock checks. Migration 0324, service and regression tests. python scripts/integration_db.py -k test_m05 passed 20/20 (375.573s), including editor replay after later edits and revocation, disconnecting/frozen denial, both writes waiting for session revocation and future clamp. Targeted service + HTTP 41/41. Full Vitest 355/355 on isolated retry. Authenticated desktop/mobile rerun pending after unrelated mobile search timeout.

AC3 confirmed. Authenticated Calendar and protected reveal on fresh ourspace_m05_final_0640_03 passed 42/42 (desktop 21, mobile 21) in 3.6m with no timeout or assertion changes. capsule_review accepted the final active-space and clock rechecks. OS-JCBY15 AC5 tracks full gates.
<!-- SECTION:NOTES:END -->

