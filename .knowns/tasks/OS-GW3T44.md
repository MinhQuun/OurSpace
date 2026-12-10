---
id: OS-GW3T44
title: Stage05.66 — Manage Photobook publishing permission
status: in-review
priority: high
labels:
  - stage05
  - m01
  - p0
  - permissions
  - publishing
  - desktop
  - mobile
createdAt: '2026-12-10T02:31:58.863Z'
updatedAt: '2026-12-10T03:15:44.780Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §5.14
  - M01 §5.15
---
# Stage05.66 — Manage Photobook publishing permission

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete PB-12's separate Publish capability: let a Photobook Owner inspect active Editor grants and explicitly grant or revoke each Editor's ability to publish, using the existing version-fenced command and audited event path. Publish rights must remain distinct from the Editor role and unavailable to other roles.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An Owner can see the current publish permission for each active Editor grant on their Photobook; Viewer/Commenter roles are not eligible.
- [x] #2 An Owner can grant or revoke Publish only for an active Editor grant, with explicit consent, current version fencing, idempotency, and actionable conflict feedback.
- [x] #3 Non-owners cannot read the publish-grant state or mutate it; changing the permission does not alter the Editor's content role or grant/revoke Book access.
- [x] #4 Authenticated two-account desktop/mobile E2E proves grant, successful Publish permission behavior, revoke, and post-revoke denial; a stale-version attempt changes no permission.
- [ ] #5 Migrations/provisioning, lint, typecheck, unit/HTTP tests, requirements tests, E2E, production build and secret/diff checks pass; commit/push use exact Stage and Related metadata.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read current Review Findings and approved M01 PB-12/PB-13 requirements; inspect the existing publish-permission route, service and SQL command. 2. Add an owner-scoped read projection for eligible Editor grants and current can_publish state, with explicit runtime EXECUTE provisioning. 3. Add an accessible Owner UI to grant/revoke Publish, preserving the existing editor role and version-fenced mutation contract. 4. Add database/API/UI regressions for Owner, non-owner, conflict/no-write, successful Publish and revoke on desktop/mobile. 5. Run lint, typecheck, unit, requirements, database/E2E and build checks; audit changed files. 6. Commit/push source with Conventional Commit plus exact Stage/Related trailers, verify remote SHA, update Build Report/task, reread Review Findings, and continue.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented owner-scoped Publish permission state and responsive editor UI, with explicit confirmation, stale-version refresh, and retry-safe command IDs. Added migration 0250 with PUBLIC execute revoked and runtime grant, plus runtime provisioning allow-list. Authenticated desktop/mobile E2E proves non-owner state/mutation denial, stale version no-write, owner grant, real Editor publish, revoke without changing Editor role or Book access, and post-revoke publish denial. Focused HTTP/service: 63/63; unit: 46 files / 234 tests; requirements: 18/18; lint/typecheck/build pass; PostgreSQL integration: 100/100; E2E: 2/2. Source push and report checkpoint remain pending.
<!-- SECTION:NOTES:END -->

