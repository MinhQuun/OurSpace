---
id: OS-T5F9HB
title: Stage05.65 — Link Photobook owners to book sharing controls
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - permissions
  - desktop
  - mobile
createdAt: '2026-12-10T02:16:18.753Z'
updatedAt: '2026-12-11T22:59:24.613Z'
completedAt: '2026-12-11T22:59:24.613Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §5.14
  - P0-M01-06
---
# Stage05.65 — Link Photobook owners to book sharing controls

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete the owner-facing entry point for PB-12 book-level sharing. Route authorized Photobook owners from the Book editor to the existing authenticated Permission Panel, which supports inspection and grant/revoke operations. Do not duplicate ACL policy or expose management controls to collaborators without owner authority.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An Owner can open the existing Permission Panel for the current Photobook from the Book editor on desktop and mobile.
- [x] #2 Non-owners do not see the owner-only sharing management link; direct access remains controlled by existing server-side authorization.
- [x] #3 Authenticated two-account browser regression proves an Owner can grant and revoke the partner's Book role and the partner's book access follows the current grant state.
- [x] #4 Lint, typecheck, focused unit/HTTP tests, authenticated desktop/mobile E2E and production build pass; diff is reviewed for secrets and unrelated files.
- [x] #5 The additive migration explicitly registers Photobook Viewer, Commenter and Editor roles while keeping Publish authority separate; granting and revoking stays version-fenced and audited by existing M10 commands.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect the current Book editor header, Permission Panel and Book-level M10 ACL contracts. 2. Add an owner-only link to /account/permissions/{bookId}, using Next Link and existing authorization. 3. Add regression assertions for Owner-only visibility and verify actual grant/revoke/access behavior with two accounts on desktop/mobile. 4. Run focused validations, then lint/typecheck/full unit/requirements/build as feasible. 5. Review Git diff and secret patterns; commit with Conventional Commit plus exact Stage/Related body; push to origin/master and verify SHA. 6. Record evidence in Stage 05 report and reread current Review Findings.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
The first desktop/mobile E2E run exposed that no M01 photobook resource-role policy exists, so the existing generic Permission Panel had no grant options. Add an additive policy migration for Viewer, Commenter and Editor, keeping Publish authority as the separate M01 capability. Verify options and grant/revoke through the real HTTP path.

Completed in source commit 1ba42896889696010a73fc0cad1caa42aa988486 and pushed to origin/master (remote SHA verified). Added migration 0249 with explicit M01 photobook viewer/commenter/editor policy (publish remains separate), owner-only link to the existing Permission Panel, and Playwright E2E for Owner grant, partner editor access, owner-only UI, revoke, and post-revoke denial. Fresh clone of migrated synthetic PostgreSQL DB; desktop/mobile E2E passed 2/2. npm run lint, npm run typecheck, npm test -- --run (46 files/230 tests), npm run test:requirements (18/18), npm run build (109 routes) all passed. No production data/services used; the disposable E2E database was dropped. Awaiting independent review.

Individual acceptance 2026-12-12. AC1 verified owner-only Next Link in PhotobookDetail and desktop/mobile PB-12 entry-point assertions. AC2 verified can_manage_page_access gating plus PB-12 partner direct-panel denial and unauthorized mutation403. AC3 verified real HTTP grant/revoke and database current-grant assertions in book-sharing.spec.ts, with post-revoke access denial. AC4 verified CI Quality689 success at597dd1a, including explicit Photobook sharing E2E, lint/typecheck/unit/build and complete DB gates; the original source was independently reviewed througha35a17a in the existing review ledger. AC5 inspected0249_m01_photobook_sharing_roles.sql registering only viewer/commenter/editor and PB-12 assertions of independent can_publish transitions and version conflicts. Latest runtime changes are confined to canvas recovery and preserve this sharing path. All task criteria verified; Stage05 final-source gate remains separate and open.
<!-- SECTION:NOTES:END -->

