---
id: OS-W9FQ84
title: Stage06.12 — M05 Event edit, cancel, restore, history, and unlink
status: todo
priority: high
labels:
  - stage06
  - M05
  - P0
  - lifecycle
  - linked-events
  - history
  - trash
  - authorization
  - database
  - desktop
  - mobile
createdAt: '2026-12-21T04:09:17.899Z'
updatedAt: '2026-12-21T04:09:17.899Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D05
  - M05 D19
  - M05 D21
  - M05 CC-06
  - M05 CC-13
  - M05 CC-17
  - M05 BR-M05-01..12
  - M05 BR-M05-45..64
  - AC-M05-10..20
  - AC-M05-53..64
---
# Stage06.12 — M05 Event edit, cancel, restore, history, and unlink

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete P0 canonical Event lifecycle and safe integration link handling. Implement versioned edits, explicit cancel/delete/restore, event history, and unlink/cancel choices that do not delete linked source data or events silently.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Authorized owner/editor can version and edit Event details/time with stale-write conflict handling; private defaults and server ACL are enforced.
- [ ] #2 Cancel, soft-delete, restore and series-level actions require explicit scope/confirmation, retain source-link safety and avoid cascade deletes.
- [ ] #3 History records actor, version and lifecycle transitions with access filtering; Trash retention and restore comply with shared platform policy.
- [ ] #4 Unlink from M03/M04 is explicit and preserves both canonical sources; canceling an Event does not mark a Plan/Activity complete or erase origin data.
- [ ] #5 Desktop/mobile E2E and fresh PostgreSQL checks cover owner/editor/invitee/partner/unrelated/revoked rights, retries, conflicts, restore and unlink races.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Read approved CC-06/13/17 and Event lifecycle/linked-module contracts. Audit current Event endpoint/service/UI and all linked-resource ownership rules. Implement only explicit, versioned lifecycle and link operations. Add DB, HTTP and two-account desktop/mobile E2E; run full gate and record source SHA.
<!-- SECTION:PLAN:END -->

