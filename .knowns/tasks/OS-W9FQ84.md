---
id: OS-W9FQ84
title: Stage06.12 — M05 Event edit, cancel, restore, history, and unlink
status: in-progress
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
updatedAt: '2026-12-22T04:48:16.635Z'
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
Finish the approved Event lifecycle contract in small verifiable slices. First implement owner/editor versioned Event edits with expected-version fencing, idempotent commands and stale-conflict UI for title/description/timing; then implement owner-only confirmed event Trash through M10 with explicit event scope, 30-day retention, audit/history and trigger-driven restore that preserves event identity, recurrence, grants and reminder state. Finally add M03/M04 unlink choices that preserve source records and retry state. For each slice: update stage/review evidence, run focused PostgreSQL and authenticated desktop/Pixel 7 E2E, independent review, then full gates and exact-source Quality before closing the task.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Started lifecycle slice: migration 0293 adds revision audit snapshots and owner/editor explicit confirmed event cancellation with optimistic version fence, replay receipt, audit/outbox. Integration test test_m05_event_cancel_is_versioned_confirmed_and_idempotent passed 1/1; existing canonical Event timing/ACL test passed 1/1 after fixing trigger actor context (command_receipts has no created_at). Restore, history read API/UI, series scope and M03/M04 unlink remain unimplemented and open.



M05 06.12 checkpoint 2026-12-22: authenticated owner cancellation is implemented with optimistic event-version checks, required explicit confirmation, replay receipt, audit/outbox, trigger-based immutable snapshots, and an ACL-gated revision history API/UI. Partner/unrelated context is denied history. The cancel command is event-scoped; series cancellation remains part of recurrence scope paths and requires follow-up integration coverage. Focused PostgreSQL integration passed 1/1 after migrations 0293-0294, including replay, stale write, missing confirmation, created/cancelled history and unauthorized history denial. Production build/typecheck passed; authenticated E2E on desktop Chromium and Pixel 7 passed 2/2 with cancellation state/version 2 and owner-only history. Migration 0293 checksum was kept stable after detecting it had already been applied; trigger correction is in 0294. Still open: broad versioned timing edits, soft-delete/30-day Trash/restore, history actor/field projection review, M03/M04 unlink/sync safety and concurrency matrix, full M05 gates and independent review.



Independent review follow-up: REV-0037 found editor cancellation was authorized by SQL but hidden in Event Detail. Migration 0295 projects server-computed can_manage from the same owner/editor rule; UI now uses it. Synthetic authenticated desktop/mobile E2E passed 2/2, including editor cancellation; focused PostgreSQL cancellation/history passed 1/1. Correction awaits independent recheck. Quality #738 failed at auth:start on base 4d77958b991fc3619a60f45e802a96cbb3a3f602 because Mailpit port 55434 was occupied; all earlier workflow jobs passed but auth suites were skipped. Remaining ACs: broad edit, Trash/restore, linked-source lifecycle, history review and multi-role/race matrix.



Independent reviewer follow-up confirmed the 0295 can_manage projection matches cancellation ACL and that the editor E2E secondary context inherits the active project's viewport/device/touch settings. Playwright rerun passed desktop and Pixel 7 mobile 2/2; `npm run lint` passed. Review finding REV-0037 is VERIFIED_FIXED.

Stage 06.12.1 versioned Event edit slice now includes migrations 0296–0298, authenticated PATCH, responsive edit controls, DST fold offset preservation/selection, optimistic versioning, reminder rescheduling and revision/audit/outbox receipts. Focused PostgreSQL passed 1/1, including editor writes, stale conflict, viewer/revoked denial, reminder preservation and replay denial after editor grant revocation. Authenticated Calendar E2E passed desktop and Pixel 7 2/2 with a DST-fold edit. Lint, typecheck, build, 315 unit tests and 18 requirements tests passed. Independent review verified both DST offset and replay ACL findings fixed; no remaining confirmed defect. Exact-source Quality #739 is still on prior pushed checkpoint 33053c2f5b103f639a18319c3a4488ac3d5e1ed8 and does not cover this current diff. Continue with Trash/restore, series lifecycle, M03/M04 unlink, remaining M05 task families, review and exact-source Quality.

Quality #739 completed with failure on checkpoint 33053c2f5b103f639a18319c3a4488ac3d5e1ed8: the Calendar attendance E2E strict locator matched the participant-added status in two DOM locations (desktop and mobile). Current uncommitted diff removes the redundant root announcement; focused attendance E2E passed 2/2 on desktop and Pixel 7. The versioned edit E2E including a New York DST-fold event also passed 2/2. Exact-source Quality still needs a rerun after the current changes are committed/pushed.
<!-- SECTION:NOTES:END -->

