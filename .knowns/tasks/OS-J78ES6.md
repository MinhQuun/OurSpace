---
id: OS-J78ES6
title: Stage05.54 — synchronize committed Photobook page list changes
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - page-manager
  - authorization
createdAt: '2026-12-08T14:03:26.014Z'
updatedAt: '2026-12-12T03:49:14.959Z'
completedAt: '2026-12-12T03:49:14.959Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage05.54 — synchronize committed Photobook page list changes

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Notify active authorized collaboration rooms in a Book after Page insertion or ordering changes commit so sessions on different Pages refresh their authorized Page list, including deletion and restore transitions.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Committed Page insertion and order changes emit a transaction-bound Book invalidation; rolled-back changes emit none, and payload does not expose Page content or identities to browser sessions.
- [x] #2 Every active room in the same Book rechecks each recipient's access to its own Page before receiving a generic invalidation; sessions in other Books and revoked recipients receive no event.
- [x] #3 Relevant PostgreSQL/WebSocket and desktop/mobile E2E cover creation, reorder, rollback and authorization; lint, typecheck, build pass.
- [x] #4 Two authenticated sessions on different Pages see committed creation and reorder through their own authorized Book projection without exposing inaccessible Page content; local canvas drafts remain intact.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add an additive transactional Book-level notification on Page insert and actual order changes, using compact Book ID only. Route it to all active rooms for that Book through existing ACL rechecks. Refresh the authenticated Book projection on invalidation and reconcile deleted-room disconnect. Extend PostgreSQL and desktop/mobile two-session regressions, validate, inspect and push task-sized changes, then update Build Report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Deleted current-Page reconciliation is tracked as remaining work: automatic unmount on connection close could destroy unacknowledged Yjs input. Keep the existing disconnected state and do not claim this case is complete.

Added migration 0230 for transaction-bound, Book-ID-only insert/order invalidations; the listener fans out to rooms of that Book and rechecks each room's Page ACL. Local lint, typecheck, production build and authenticated desktop/mobile E2E passed 2/2; the browser test uses two sessions on different Pages and verifies new Page and reorder propagation. Focused fresh PostgreSQL/WebSocket integration passed 1/1 including rollback silence, unrelated Book isolation, and revoked recipient closure. The initial cross-Book assertion counted listener-reconnect invalidations, so it was corrected to isolate the later page-order event and reran successfully. ACs involving inaccessible Page content and local drafts remain open until directly covered, as does current-Page deletion reconciliation; no full M01 realtime claim.

Follow-up authenticated desktop/mobile E2E passed 2/2: while Editor is on a different Page with a local canvas text draft, Owner makes a separate Page private and adds another Page. The draft remains visible while refresh is deferred; after reverting the draft the new Page appears, and the actual authorized Book API response omits the private Page ID. First run lacked confirmation-dialog acceptance, and another exposed the mobile tools panel being closed; both test setup issues were corrected before the successful run. Lint and typecheck passed; task remains in review pending CI. Deletion of the currently edited Page with unacknowledged Yjs updates remains a separate unresolved M01 requirement.

Individual acceptance 2026-12-12. AC1 inspected0230 transaction-bound pg_notify carrying Book ID only, triggered on insert/order changes. AC2 traced Book-room invalidation recipient reauthorization and other-Book isolation in collaboration server. AC3 mapped to full PostgreSQL/WebSocket integration104/104 and CI Quality689. AC4 observed in latest409cfdc desktop/mobile collaboration run2/2: peer Page creation/reorder, private Page omitted from authorized API, and unsaved canvas text retained until resolved. Existing current-Page deletion cases are covered by separate taskOS-VPECKN and do not prevent acceptance of this scoped insert/order propagation task. Four criteria accepted individually.
<!-- SECTION:NOTES:END -->

