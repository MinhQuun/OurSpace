---
id: OS-0S5FV9
title: Stage05.96 — coordinate Publish with other editors pending changes
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:14.737Z'
updatedAt: '2026-12-15T07:01:47.154Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 UC-10
  - M01 EX-13
  - AC-61
---
# Stage05.96 — coordinate Publish with other editors pending changes

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §8.10 UC10 EX13 explicitly covers A publishing while B edits. Current publish gates only local active-page pending state. Implement authorized remote pending-state coordination and truthful publish feedback/confirmation without declaring another editor's unsaved work committed. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Presence reports each authorized editor session's pending-save state only for the Page the viewer can read; disconnect and access revocation clear or invalidate that state without exposing private Page metadata.
- [ ] #2 Remote Simple text edits and Advanced Canvas drafts that are not yet acknowledged as saved block Publish with a clear explanation; no remote edits are represented as committed by the publish confirmation.
- [ ] #3 Once all active authorized sessions report saved, Publish becomes available again; an unavailable or reconnecting presence channel fails closed until state can be verified.
- [ ] #4 WebSocket/database and authenticated desktop/mobile tests prove authorized pending-state visibility, private Page isolation, Publish block and recovery after durable acknowledgement, and disconnect/revoke handling; independent review and final-source CI pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1) Trace the authenticated Book presence room, current-page intent validation, permission-filtered roster projection, and server Publish/version-fence path. 2) Extend the transient presence protocol to report the active editor’s save state for the currently authorized Page; reject malformed/stale states and clear state on disconnect/revoke. 3) Surface remote pending-save status in the Book editor and disable/request confirmation for Publish until all active authorized editors on the relevant Page report saved; never claim their work was included before it is durable. 4) Add deterministic WebSocket/API and desktop/mobile E2E allow/deny, pending, ack, timeout/disconnect, and revoke coverage. 5) Run focused gates, obtain independent review, and close only on final-source CI.
<!-- SECTION:PLAN:END -->

