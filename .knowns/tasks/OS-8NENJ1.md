---
id: OS-8NENJ1
title: Stage05.9 — M01 realtime collaboration local POC
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - poc
  - collaboration
createdAt: '2026-12-04T02:55:02.624Z'
updatedAt: '2026-12-05T08:00:28.390Z'
completedAt: '2026-12-05T08:00:28.390Z'
timeSpent: 0
parent: OS-P6KX1A
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-23
  - AC-25
  - AC-26
  - AC-30
  - AC-37
  - AC-39
  - AC-40
  - AC-44
---
# Stage05.9 — M01 realtime collaboration local POC

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Run the mandatory Architecture A realtime proof of concept before choosing the editor collaboration engine. Establish a standalone WebSocket collaboration service and a real Yjs/Hocuspocus provider connected to the existing M01 Page authorization and PostgreSQL persistence contracts. The POC must test two independent account sessions and concurrent text/object/page operations; it must not claim production or P0 completion until save durability, ACL revocation, reconnect and mobile/browser behavior are proven. Compare against Supabase Realtime only with measured evidence, and document hosting/runtime implications without deploying services.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Launches a separate local WebSocket collaboration server and two independent Yjs providers; concurrent edits propagate over WebSocket without polling and converge for concurrent text plus independent object/page changes.
- [x] #2 Collaboration sessions authenticate real active OurSpace accounts and are authorized for the specific Book/Page; Viewer/Commenter/unauthorized sessions receive no Draft bytes or mutation path.
- [x] #3 Server-side authorization is rechecked before accepted mutations; revocation/disconnect while connected blocks subsequent writes and reconnect requires fresh authorization.
- [x] #4 A saved acknowledgment is emitted only after the update is durably committed in PostgreSQL; reconnect/server restart reloads the committed state, while uncommitted/offline edits are not labeled Saved.
- [x] #5 Record actual propagation latency and dependency/runtime findings; run focused two-account DB/WebSocket regressions plus lint, typecheck, unit, requirements, and build. Keep the POC local only and do not claim production or full M01 realtime P0.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read M01 spec sections 8.1–8.10 and 13.4, the current Architecture A POC plan, and the installed Next.js custom-server docs. 2. Compare current package/runtime and database authorization boundaries with the POC criteria. 3. Implement a local-only real WebSocket/CRDT integration in an independently hosted service; avoid polling and avoid changing current Draft readers until the POC is measured. 4. Add two-account PostgreSQL/WebSocket tests for concurrent text and independent state, persisted acknowledgment/restart/reconnect, and permission revocation. 5. Run targeted DB integration, full applicable static/unit/build gates, record measured latency and limitations, scan the scoped diff, commit/push, verify CI/remote, update Build Report, reread Findings and continue.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Focused PostgreSQL + real Hocuspocus WebSocket probe passes with independent Owner, Editor, Viewer, Commenter, and unauthorized session fixtures. Concurrent Y.Text/object/page-order updates converge; Viewer, Commenter, and unshared active account receive no Draft bytes; each incoming frame is reauthorized; revocation closes the live writer; Yjs updates are stored as binary records with audit/outbox in the same PostgreSQL transaction before acknowledgment and broadcast; server restart reconnect restores committed state; Published state is write-denied. Measured local propagation: 32.11 ms, 2 persisted updates. npm lint, typecheck, Vitest 27 files/119 tests, requirements 18/18, Next.js build 103 pages, Python compilation, node --check, and git diff --check pass. npm audit endpoint could not be reached in this run; prior dependency audit/fix was clean. This is a local architecture POC only; no browser/mobile editor, deployment, or full M01 P0 claim.

Source commit 68f07e0857729dc36eb4a308bd781304817de7fc pushed to origin/master and verified against git ls-remote. Build Report records the test evidence; `npm audit --omit=dev --audit-level=high` could not access registry.npmjs.org during this run, so that check remains unverified.

Closed the local-architecture POC only; this is not production readiness or completion of all M01 realtime P0. Existing real two-account PostgreSQL/Hocuspocus evidence covers concurrent Yjs text/object/page changes, per-frame ACL/revocation, Viewer/Commenter denial, durable PostgreSQL acknowledgment, restart/reconnect, and measured local propagation. Source is included in tested HEAD 77b2ef8; GitHub Quality run 496 (47495572501) passed all 34 steps including full DB/runtime/Storage and Photobook desktop/mobile E2E. Local lint/typecheck/unit/requirements/build checks were previously green.
<!-- SECTION:NOTES:END -->

