---
id: OS-VPECKN
title: Stage05.55 — preserve unsynced text when current Page is removed
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - offline
  - draft
  - authorization
createdAt: '2026-12-08T14:11:04.757Z'
updatedAt: '2026-12-12T04:10:10.145Z'
completedAt: '2026-12-12T04:10:10.145Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage05.55 — preserve unsynced text when current Page is removed

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Protect unacknowledged collaboration input when the current Page is removed or access changes and a list refresh would otherwise unmount its editor.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Any local Yjs update marks the current editor as pending synchronously until its durable acknowledgment; Book refresh cannot unmount that editor while pending.
- [x] #2 If the current Page disappears or permission is revoked, the UI shows an interrupted/error state and preserves unacknowledged local text without persisting unauthorized changes; if there are no pending changes, it reconciles to an authorized Page.
- [x] #3 A real two-session desktop/mobile E2E holds an outbound edit, deletes its Page from the other account and verifies retained draft, denied persistence, and safe reconciliation for a clean session; lint, typecheck and build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Expose a stable callback for local Yjs pending acknowledgments, integrate it with existing deferred refresh guards and invoke a guarded refresh on disconnect. Keep the Yjs editor mounted while pending; surface the reason and avoid claiming saved. Exercise deletion/revocation with real database and two authenticated browser sessions, then validate and push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Local Yjs updates synchronously mark the parent pending until matching durable acknowledgments. Book refresh and Page Manager navigation defer while pending, preserving the mounted editor; disconnect triggers a guarded refresh so a clean deleted Page reconciles. Offline/error fields are read-only, selectable and copyable. Authenticated desktop/mobile E2E passed 2/2: clean deleted Page switches to an authorized Page; a held outbound update survives deletion visibly, is read-only, blocks accidental navigation, and is absent from canonical DB before and after held frames are released. Lint, typecheck and production build passed. This preserves the in-memory session only; reload/tab close persistence and other navigation surfaces remain outside this slice. CI pending.

Individual acceptance2026-12-12: AC1 traced collaboration-editor document.update synchronous pending callback and matching SHA acknowledgement accounting; detail.loadBook rechecks pending before replacing Book state. AC2 traced readonly/selectable interrupted editor and guarded clean reconciliation. AC3 verified current two-account scenario's clean Page removal, held outbound text through peer deletion, blocked navigation and canonical DB denial before/after frame release, passing in full authenticated M01 desktop/mobile22/22 on084e444. Earlier source was independently reviewed througha35a17a, and later guarded refresh changes through409cfdc. All three scoped criteria accepted. In-memory draft preservation is the stated scope; Stage05 final source/CI gate remains open.
<!-- SECTION:NOTES:END -->

