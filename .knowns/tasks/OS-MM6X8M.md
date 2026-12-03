---
id: OS-MM6X8M
title: Stage05.7 — M01 responsive Page privacy controls
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - page-acl
  - ui
  - mobile
  - review-rev-0018
createdAt: '2026-12-03T09:42:56.284Z'
updatedAt: '2026-12-03T10:02:05.525Z'
timeSpent: 0
parent: OS-P6KX1A
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D08
  - AC-46
---
# Stage05.7 — M01 responsive Page privacy controls

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add an accessible responsive Page Manager section to the Photobook detail view so the authenticated Book Owner can see each currently accessible Page and use the new D08 privacy override command to switch it between inherited Book access and private. Keep mutation authorization server-side, version-fenced and confirmed; refresh the authoritative Book projection after success. Editors, Viewers and Commenters must not receive mutation controls. This slice is limited to privacy management for existing Pages; add/duplicate/delete/reorder remain separate follow-up work.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Only the Book Owner sees privacy controls for every Page in the current Book projection; other roles cannot invoke mutations from the UI and remain protected by the API authorization boundary.
- [x] #2 The owner can switch each Page between inherited and private with explicit confirmation, using the current Page version and a fresh command ID; success refreshes the Book and displays the resulting state.
- [x] #3 Stale-version, forbidden, and network failures show accessible feedback and do not optimistically misrepresent the Page access state.
- [ ] #4 Desktop and mobile browser regressions cover owner allow, non-owner hidden controls, successful private/inherited changes, and accessible failure feedback; lint, typecheck, unit, requirements, build, and CI pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read D08/PB-05 and current Photobook detail API/UI contracts; inspect the Next.js 16 app-router and accessibility guides. 2. Add an Owner-only Page privacy manager showing only the actor-authorized Page projection, with separate accessible state per Page and command state. 3. Call PATCH /api/photobooks/{bookId}/pages/{pageId}/access with confirmed=true, current version and a new command ID; reload authoritative detail after success and surface failures. 4. Add desktop/mobile E2E assertions for owner, editor/viewer denial/hidden control, toggles, and failure handling. 5. Run focused E2E and all required local gates, review scope/secrets, commit and push this task, verify GitHub CI and remote SHA, update Build Report, reread all current Findings before starting the next task.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation and local verification recorded 2026-12-03: migration 0181 exposes owner-only page access state; detail service merges manager state; responsive owner controls call version-fenced PATCH and reload authoritative data. E2E now checks owner state toggles, 409 stale feedback, 403 feedback, network failure feedback without optimistic state changes, Editor/Viewer controls absent on desktop and mobile. Local Playwright passed 2/2. lint, typecheck, Vitest 27 files/111 tests, requirements 17/17, Python compilation, build (41 pages) passed. AC4 remains open pending GitHub CI.
<!-- SECTION:NOTES:END -->

