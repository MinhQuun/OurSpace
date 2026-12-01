---
id: OS-TQF8Y3
title: Stage04 — Enable and verify album sharing UI
status: in-progress
priority: medium
labels: []
createdAt: '2026-12-01T03:55:29.199Z'
updatedAt: '2026-12-01T06:20:17.757Z'
timeSpent: 0
---
# Stage04 — Enable and verify album sharing UI

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.113: actual UI grant/revoke from album detail, partner library visibility and owner grant verification.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner grants viewer from album detail permission link using explicit confirmation.
- [x] #2 Partner sees shared album after grant and loses it after UI revoke on desktop/mobile.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Seed paired synthetic accounts and empty album; operate actual permission form, switch session to partner library, then revoke through UI and recheck. Run lint/typecheck and actual desktop/mobile E2E; scan/commit/push with task records.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Initial desktop/mobile E2E failed: no sharing options. SQL0051 joins resource_role_policies but no production M02 album policy exists. Add migration0140 viewer/editor per BRD10.1; existing ACL commands enforce owner-only sharing. Not a fixture workaround.

Applied SQL0140 locally with checksum verification PASS. Initial UI test exposed missing production role policy, now corrected per BRD10.1. Lint/typecheck/build PASS. Real UI E2E desktop5.7s/mobile5.4s, 2/2 PASS15.2s: owner grants viewer, partner sees and opens album read-only, owner revokes, partner library becomes empty. Pending commit/push.
<!-- SECTION:NOTES:END -->

