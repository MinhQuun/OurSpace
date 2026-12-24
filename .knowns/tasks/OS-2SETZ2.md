---
id: OS-2SETZ2
title: Stage06.39 — M05 personal Anniversary reminders and protected dispatch
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
  - reminders
createdAt: '2026-12-24T06:38:55.656Z'
updatedAt: '2026-12-24T07:04:52.600Z'
completedAt: '2026-12-24T07:04:52.600Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - P0-M05-03
  - P0-M05-05
  - AC-M05-61
---
# Stage06.39 — M05 personal Anniversary reminders and protected dispatch

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
UC-M05-06, UC-M05-15, CC-09. Support independent offsets on the Anniversary source and verify real Notification Center delivery while a linked Capsule is sealed.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Configure independent Anniversary reminder offsets for each authorized account from Calendar and persist changes.
- [x] #2 Compute the occurrence in the reference timezone including Feb 29 policy. Respect quiet hours and suppress duplicate or unauthorized notifications.
- [x] #3 Prove generic notifications while a linked Capsule is sealed, authenticated desktop/mobile views, PostgreSQL denial and revoke.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Use reference-zone dates and per-viewer offsets. Gate dispatch and notification reads on the live Anniversary ACL. Verify today, annual rollover, quiet hours, cancellation, replay, revoke and linked secret redaction with SQL and both browser projects.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
06.39 on master base 1848d9f93bcc563467ba06135a3cb2c2ccc6fefd. Independent reviewer capsule_review accepted corrections. Local unit 354/354, requirements 18/18, lint, typecheck, build passed. Selected PostgreSQL M05 20/20 (313.654s), with final post-lock concurrent reminder test rerun 1/1. Fresh ourspace_m05_final_0639_03 authenticated Playwright 42/42 (Calendar 20 per project, Secret Surprise 1 per project). Full test:db and final Quality pending. 0323 and test_m05_anniversary_reminders_respect_zone_access_quiet_hours_and_replay cover separate recipient offsets, reference-zone and leap date rules, quiet deferral, duplicate suppression and concurrent revocation. capsule.spec.ts verifies the actual generic notification in the recipient UI and unchanged owner settings.
<!-- SECTION:NOTES:END -->

