---
id: OS-VTA8VY
title: Stage05.34 — PB-08 non-destructive current Page template preview
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - template-library
  - authorization
  - collaboration
  - desktop
  - mobile
createdAt: '2026-12-08T02:20:12.868Z'
updatedAt: '2026-12-08T02:33:53.791Z'
completedAt: '2026-12-08T02:33:53.791Z'
timeSpent: 805
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md
---
# Stage05.34 — PB-08 non-destructive current Page template preview

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the PB-08 BRD §5.10 action to preview how a selected built-in template compares with the currently selected Page before choosing the already-supported create-new-Page action. Keep the preview read-only; never overwrite the current Page or disturb Yjs collaboration, Page versions, M02 media usage or an immutable Published snapshot.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The selected template can be previewed in the context of the current Page, with clear labels for existing content and proposed template layout and orientation compatibility.
- [x] #2 Preview is read-only: cancel/close/selection leaves Page content, title, versions, collaboration document/updates, M02 usage links, and publication snapshot unchanged.
- [x] #3 Applying remains the existing explicit create-new-Page action; no current Page mutation is sent from preview, and access restrictions remain enforced.
- [x] #4 Authenticated desktop/mobile E2E and focused UI/unit checks prove preview, cancel, orientation choices, and no writes to the current Page.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect existing page replacement/edit commands, collaboration sessions and authorization boundaries. 2. Define acceptance criteria for preview, confirmation, optimistic version conflicts, active shared editing, media usage preservation and Published-to-Draft revisions. 3. Implement an atomic server-side replace-template command that resolves canonical template data, authorizes Book/Page Editor, requires expected Page/Book versions and explicit consent, preserves/revokes M02 usage links safely, and writes audit/outbox. 4. Wire desktop/mobile template preview with a destructive-content confirmation and clear conflict response. 5. Verify unit, HTTP, PostgreSQL, desktop/mobile E2E; review diff/secrets, commit and push this task; update Build Report separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Re-read BRD §5.10. The approved action explicitly requires previewing a current-Page template change; this task is scoped to that read-only preview. Inspection of `m01.photobook_collaboration_tickets`, Hocuspocus `beforeHandleMessage`, and Yjs collaboration materialization showed that an atomic current-page replacement would require coordinated document reset/invalidation beyond this preview slice. Therefore do not add a destructive current-page apply action here.

Implemented a responsive, accessible current-Page/template comparison preview. It shows the existing Page title, first text layer, layer count and media count alongside the selected canonical template; orientation guidance remains visible. The preview is explicitly read-only, and applying the selected template still creates a new Page. Authenticated E2E seeds existing Page content and verifies preview sends no create request and leaves content/version unchanged, then creates/publishes the new Page and verifies Reader/PDF. Verification: lint, typecheck, full Vitest 39 files/197 tests, requirements 18/18, build 108 routes, desktop/mobile E2E 2/2, changed-file secret scan 7 files no findings, git diff --check clean for product source.
<!-- SECTION:NOTES:END -->

