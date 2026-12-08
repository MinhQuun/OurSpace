---
id: OS-8EC58F
title: Stage05.24 — M01 per-session safe collaborative Undo/Redo
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - undo
  - redo
  - mobile
  - e2e
createdAt: '2026-12-07T02:50:08.247Z'
updatedAt: '2026-12-07T03:02:15.525Z'
completedAt: '2026-12-07T03:02:15.525Z'
timeSpent: 698
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-21
  - AC-32
---
# Stage05.24 — M01 per-session safe collaborative Undo/Redo

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the approved M01 collaborative personal Undo/Redo requirement (BR-RT-011, Master Spec AC-21 and AC-32) for the current real-time Page title/text editor. Each browser editing session must undo only its own safe local changes, synchronize undo/redo as normal durable Yjs updates, preserve another actor's independent edits, and explain/decline any unsafe operation. Keep Published and revoked sessions read-only; do not expand this text slice into a claim that object/page Undo is complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The desktop and mobile collaborative Page editor exposes accessible Undo/Redo controls backed by one history per browser editing session; only local editable Draft title/text operations are added to that session's history, with accurate enabled/disabled state.
- [x] #2 Undo/Redo applies a safe inverse of the actor's own operation and emits a normal collaborative Yjs update; the other active session converges and the editor reports Saved only after durable server acknowledgement.
- [x] #3 An undo cannot remove another actor's independent edit. When the target operation cannot be safely inverted, the editor declines it with an accessible explanation instead of changing the collaborator's content. Published, revoked, and unauthorized sessions cannot use Undo/Redo to mutate data.
- [x] #4 Automated unit and authenticated desktop/mobile two-session E2E verify per-session ownership, undo/redo, independent concurrent edits, durable convergence, and access boundaries.
- [x] #5 Lint, typecheck, unit, requirements, relevant DB/E2E, production build, diff/secret review, Build Report, task history, and remote push are verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Trace existing Yjs local and remote transaction origins and the authenticated durable-ack lifecycle. 2. Add session-scoped UndoManager and accessible Undo/Redo controls for collaborative Page title/text; do not include remote transactions in local history. 3. Verify independent collaborator edits remain after a local undo, and confirm undo/redo are acknowledged through existing persistence before Saved. 4. Add focused unit and authenticated two-session desktop/mobile regressions. 5. Run relevant quality gates, record evidence, inspect and push task-sized commits.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation and verification completed on 2026-12-07. Source commit c0c203b521cc2b415e44bf7c9250af5d7899070c is on origin/master. Lint/typecheck passed; Vitest 34 files/166 tests; requirements 18/18; production build 107 pages; authenticated two-session E2E passed desktop 1/1 and mobile 1/1 against isolated ourspace_codex0520 migration 0207; diff check and staged secret-pattern scan clean. Detailed evidence recorded in Docs/03_OURSPACE_BUILD_REPORT.md. Scope is collaborative Page title/text, not page/object-wide undo.
<!-- SECTION:NOTES:END -->

