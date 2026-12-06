---
id: OS-YRZA51
title: Stage05.20 — M01 Advanced Editor move and resize Page elements
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - advanced-editor
  - canvas
  - page-layout
createdAt: '2026-12-06T06:38:30.816Z'
updatedAt: '2026-12-06T07:40:01.751Z'
completedAt: '2026-12-06T07:39:59.120Z'
timeSpent: 2424
---
# Stage05.20 — M01 Advanced Editor move and resize Page elements

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add a real Advanced Editor canvas operation for moving and resizing existing Photobook Page text/image elements. Store stable normalized geometry without changing media source references, protect writes with current Page ACL, expected Page version, idempotency/audit/outbox, and wire pointer/touch controls that work at desktop and mobile sizes. This is an incremental slice and does not claim Advanced Editor P0 complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 In Draft Advanced Editor, owner/editor can select an existing text or image element and move or resize it with pointer or touch controls; keyboard-accessible numeric geometry controls provide the same operation.
- [x] #2 Geometry is stored in a stable normalized page coordinate system, survives reload and viewport changes, and does not change element IDs, text, image mediaId/variantId, or unrelated content.
- [x] #3 A versioned authenticated server command rechecks current Book/Page ACL and Draft state, accepts an idempotency command ID and expected Page version, and records audit/outbox effects; stale or unauthorized changes do not persist.
- [x] #4 Authenticated PostgreSQL-backed desktop and mobile tests verify move/resize persistence, source media identity, retry behavior, stale-version conflict, and denial after access loss or Published state.
- [x] #5 Lint, typecheck, relevant unit/database/browser tests, production build, Build Report, a focused commit, and remote push are verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read the approved M01 Advanced Editor requirements and latest review findings; identify the persisted Page Element shape and current Simple Editor interactions. 2. Define normalized geometry and a versioned, idempotent SQL/service/API command that preserves every unrelated JSON field and enforces current owner/editor Draft ACL with audit/outbox. 3. Add a dedicated canvas layer with selection, pointer/touch move and resize handles plus keyboard-accessible geometry controls, leaving the existing CRDT text editor and media references intact. 4. Add PostgreSQL/service tests and authenticated desktop/mobile E2E for persistence, conflict, retry, ACL revocation, and Published denial. 5. Run quality gates, inspect diff/secrets, commit/push code, update Build Report in a separate verified commit.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Deferred after inspecting current Book detail: the Published Reader exposes only the first Page to read-only users, leaving the more direct M01 P0 Reader page-navigation gap ahead of Advanced Editor layout work. Return to this task after the Reader path is complete.

Resume audit: Stage05.19 Reader navigation was completed at e5d4974 and report at de11bb9. Read current Goal V1.1, Approved Master Spec M01 §§6.4–6.7 and AC-16–AC-35, current review findings through its latest 2026-12-04 reconciliation, Code Rules, and local Next 16.4.6 client-component docs. Review shows REV-0015 is the remaining open finding; latest reconciliation lists REV-0028 verified, three fixed-pending-review items and no new high/critical finding. Current repo history heuristic audit scanned 3,053 blobs with no secret-pattern finding; the manually-review binary list contains only public approved document/media files the PO authorized. This task directly advances Approved M01 AC-17 and STAGE 05 Advanced Canvas move/resize.

Implementation completed and validated in isolated synthetic PostgreSQL: owner retries create one audit/outbox event; unrelated sticker/media refs stay unchanged; stale page version and revoked private-page editor grant are denied without version change. Authenticated desktop and Pixel 7 E2E passed for numeric save, pointer move/resize, source identity preservation, and hiding the layout canvas while Published. Quality gates: lint, typecheck, full Vitest 158/158, requirements 18/18, focused DB integration passed, build passed, npm audit found 0 vulnerabilities, history scan 3,066 blobs with no findings. Existing local DB `ourspace` remains untouched because its recorded checksum for migration 0161 differs from current repository; E2E used isolated `ourspace_codex0520`. Code/report commits and remote verification remain to be recorded.

Task closed after source commit 8207e32a4d1ab0212adfac66a00269cfdaeb2e3c and Build Report commit 7eb8532bcdd905d3472f8078d67c01a6852776c7 were pushed to origin/master and directly verified with git ls-remote. Work is the move/resize implementation slice only; the remaining Stage05 tasks continue the full Advanced Editor and M01 P0.
<!-- SECTION:NOTES:END -->

