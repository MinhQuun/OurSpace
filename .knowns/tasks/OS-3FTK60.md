---
id: OS-3FTK60
title: Stage05.67 — Reconnect Photobook collaborators after restore
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - publication-history
  - restore
  - collaboration
  - e2e
createdAt: '2026-12-10T03:28:22.016Z'
updatedAt: '2026-12-10T03:54:32.351Z'
completedAt: '2026-12-10T03:54:32.351Z'
timeSpent: 0
fulfills:
  - M01 PB-11
  - UC-M01-12
  - P0-M01-08
---
# Stage05.67 — Reconnect Photobook collaborators after restore

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 PB-11 / UC-M01-12 / P0-M01-08. Ensure an active collaborator whose WebSocket session is fenced by publication restore detects the new collaboration generation, reloads the restored canonical Draft, and reconnects without replaying stale updates.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 After an owner restores a publication, an active Editor session is fenced from the prior collaboration generation and cannot persist any old-generation write over the restored Draft.
- [x] #2 When the Editor has no local unconfirmed changes, it detects the generation change, loads canonical restored Page data, reconnects using a fresh generation ticket, and can persist a new edit.
- [x] #3 If the Editor has local unconfirmed changes during restore, its visible text is preserved and the UI clearly instructs the user to copy it; it is not silently discarded or replayed.
- [x] #4 Authenticated real PostgreSQL and WebSocket Playwright coverage passes in both desktop and mobile projects; lint, typecheck, unit tests, requirements checks, and production build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Re-read the review findings and inspect the restore notification, generation ticket, client reconnect, and existing PB-11 E2E. 2. Add a real owner/editor browser regression proving generation change after restore rejects stale writes and the editor reconnects to restored content on desktop/mobile. 3. Fix client generation refresh without discarding local unconfirmed edits. 4. Run focused E2E plus lint/typecheck/unit/requirements/build as applicable. 5. Review staged diff and secret scan; update Stage 05 report; commit source/task with Stage/Related body, push master, and verify the remote SHA.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Fixed the generation-change notification listener to inspect every generation-specific room for the affected Book/Page; prior code only looked up the generation-1 room, leaving generation-2 sessions alive after a second restore. The Editor checks a fresh ticket after disconnect/status loss/authentication failure. Clean sessions remount from canonical restored Page data and persist new-generation edits; pending local edits remain visible with a copy-before-reload alert and are not replayed. Real PostgreSQL/API/WebSocket E2E passed desktop/mobile 2/2, including two restores, generation 1→2→3, post-reconnect write, held unsaved update preservation, no stale DB write, and fresh reload. Lint, typecheck, 46 files/234 unit tests, 18 requirements checks, production build (109 routes), and node --check passed. Separate existing PB-11 publication-history UI regression remains open: authenticated API preflight returns the 26 snapshots, but the UI list assertion fails before restore interaction on desktop/mobile; this test was not counted as passing.
<!-- SECTION:NOTES:END -->

