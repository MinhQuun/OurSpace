---
id: OS-RQN8S3
title: Stage05.30 — Persist solid Page backgrounds in the Photobook Advanced Editor
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - advanced-editor
  - background
  - mobile
  - database
  - e2e
createdAt: '2026-12-07T09:10:23.688Z'
updatedAt: '2026-12-07T09:27:35.286Z'
completedAt: '2026-12-07T09:27:35.286Z'
timeSpent: 998
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-16
  - AC-22
  - AC-38
---
# Stage05.30 — Persist solid Page backgrounds in the Photobook Advanced Editor

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the approved M01 P0 Page background Page Element as a user-selectable solid background color. Keep it separate from foreground layers and persistent on the canonical versioned Page content so it survives collaboration, reload, Published Reader and permission-filtered PDF. This task covers solid colors and reset; background images/patterns remain a separately scoped slice if approved evidence requires them.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An authorized Editor can set and reset a bounded, validated solid Page background color from accessible responsive desktop/mobile controls; color is applied beneath all Page elements.
- [x] #2 Background color survives reload/collaboration materialization and appears consistently in the Published Reader and authorized PDF without changing foreground element geometry or visibility.
- [x] #3 Focused service/HTTP/PostgreSQL and authenticated desktop/mobile E2E tests cover create/update/reset, exact and altered retries, stale and unauthorized requests, Reader and PDF; lint, typecheck, related tests, requirements and production build pass.
- [x] #4 The authenticated version-fenced idempotent update rechecks current Book/Page Editor authorization, including private Page grants, and Draft state; stale, unauthorized and invalid changes do not mutate content, while success emits one receipt, audit event and outbox event.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Trace the canonical Page JSON, runtime command, ACL, audit/outbox, collaboration and rendering paths; read the installed Next.js route handler guide before touching a route. 2. Add a strict authenticated versioned/idempotent PostgreSQL update for the Page background with private Page/Draft/lock authorization. 3. Add accessible responsive controls and render the color below foreground elements in editor, Reader and PDF. 4. Add service/HTTP/PostgreSQL and authenticated desktop/mobile E2E coverage. 5. Run lint, typecheck, relevant unit tests, requirements, production build, PostgreSQL and focused E2E; scan staged diff; commit/push source. 6. Update Build Report and Known task separately, push, and reread the complete review findings before the next task.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Source commit ada90ffdb1f878311cb8bb13f03c7ec78d695463 pushed to origin/master and ls-remote verified. Verification: npm run lint PASS; npm run typecheck PASS; npm test 36 files/186 tests PASS; npm run test:requirements 18/18 PASS; npm run build PASS (108 pages/routes); focused fresh PostgreSQL integration test PASS; authenticated Photobook desktop/mobile E2E 2/2 PASS, covering background apply/reset, reload, Reader and PDF. Main shared local database migration was intentionally not modified after it reported an existing 0161 checksum mismatch; integration/E2E used a newly created synthetic isolated database.
<!-- SECTION:NOTES:END -->

