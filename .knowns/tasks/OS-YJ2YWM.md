---
id: OS-YJ2YWM
title: Stage05.56 — guard Publish and browser exit for unsaved collaboration
status: in-review
priority: high
labels:
  - stage05
  - m01
  - p0
  - collaboration
  - offline
  - publish
  - draft
createdAt: '2026-12-08T14:15:53.384Z'
updatedAt: '2026-12-08T14:51:10.128Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage05.56 — guard Publish and browser exit for unsaved collaboration

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Honor M01 save-state requirements by preventing Publish while the active text collaboration is not confirmed saved and warning before browser unload when local text updates are unacknowledged.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Publish is unavailable and explains why while the collaboration editor is connecting, offline, saving or error, and is enabled only after the active Page's local changes receive durable acknowledgments.
- [x] #2 When unacknowledged Yjs edits exist, a browser beforeunload handler requests the native warning; it does not request a warning after acknowledged changes.
- [x] #3 Authenticated desktop/mobile E2E holds an outbound update, verifies Publish is blocked and an unload event is canceled, then releases and verifies saved, Publish enabled and no unload warning; lint, typecheck and build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Expose collaboration save status to the parent without restarting its WebSocket; track current Page status and pending changes synchronously. Gate Publish with clear feedback and attach a browser beforeunload handler that checks pending state. Add two-session browser regression covering pending, ack, disconnect and clean state; validate and push with Build Report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
On the combined worktree, the authenticated two-session desktop/mobile E2E passed 2/2 with an actual beforeunload dialog dismissed during held Yjs frames, Publish disabled while pending/offline and enabled after durable ACK, and clean synthetic beforeunload events not canceled. Lint, typecheck and production build passed; full Photobook suite also passed 10/10 with two deliberate probes skipped before the final 429-only guard additions. The Canvas new-text input resets after successful insertion so a committed value is not mistaken for an unsaved draft. This guards the active Page and in-memory draft; local persistence across reload or other collaborators' pending work remains outside this slice. CI pending.
<!-- SECTION:NOTES:END -->

