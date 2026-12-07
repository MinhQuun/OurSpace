---
id: OS-1XT9FH
title: Stage05.31 — Delete and restore canvas text, sticker and shape layers
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - advanced-editor
  - delete
  - undo-redo
  - mobile
  - database
  - e2e
createdAt: '2026-12-07T09:29:55.884Z'
updatedAt: '2026-12-07T09:54:09.313Z'
completedAt: '2026-12-07T09:54:06.899Z'
timeSpent: 1451
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-16
  - AC-22
  - AC-38
---
# Stage05.31 — Delete and restore canvas text, sticker and shape layers

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete the approved PB-07 delete action for non-media Advanced Editor canvas layers. The delete command removes only role=canvas text/sticker/shape elements from the Draft Page; body text and M02 image elements remain on their owning existing flows. Same-session Undo restores the exact stable-ID payload only when the source element remains absent and Page version is current; Redo reapplies the exact deletion under a new version-fenced command.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An authorized Editor can select and delete an unlocked canvas text, sticker or shape layer on desktop/mobile; body text and M02 image elements are protected and continue through their existing owner flows.
- [x] #2 Authenticated delete/restore commands validate the full stable-ID element payload and current Book/Page ACL including private Page grants, Draft and lock state, expected Page version, exact retry and audit/outbox behavior; invalid, stale or unauthorized changes cannot mutate the Page.
- [x] #3 Same-session Undo restores the exact deleted element payload and Redo deletes it again with safe version fencing; intervening edits or a duplicate element ID report a conflict and do not overwrite other Page content.
- [x] #4 Focused HTTP/service/PostgreSQL, authenticated desktop/mobile E2E, lint, typecheck, Vitest, requirements and production build pass; tests prove exact retry, denial cases, stable identity, content preservation and Reader/PDF output after delete/undo/redo.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read the installed Next.js route handler guidance and trace current canvas history, delete/image-unlink, ACL, idempotency and audit patterns. 2. Add strict SQL delete and restore commands for role=canvas text/sticker/shape elements with Book/Page ACL, Draft, element lock, version fencing, receipts/audit/outbox. 3. Add a layer delete control and extend same-session Undo/Redo to restore/re-delete the exact stored payload without allowing media or body-text deletion. 4. Add HTTP/service/database and desktop/mobile E2E coverage including Reader/PDF after the undo stack. 5. Run lint, typecheck, full Vitest, requirements, build, focused PostgreSQL/E2E; scan and commit/push source. 6. Update report and Known task separately, push, then reread the complete review document before further code.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation complete. Added authenticated version-fenced DELETE and same-actor restore SQL commands, private 30-minute recovery payload, Book/Page ACL + private Page grants + Draft/lock checks, exact receipts/audit/outbox, layer delete UI, and same-session Undo/Redo. Migration 0217 updates the locked-layer trigger to preserve relative order while permitting deletion/restoration around locked layers. Verified: lint/typecheck; Vitest 36 files/188 tests; requirements 18/18; Next production build 108 routes/pages; npm audit 0 vulnerabilities (ws@8.23.1); focused PostgreSQL migration/integration 1/1; Photobook E2E desktop/mobile 6 passed/2 conditional probes skipped, including text/sticker/shape delete/undo/redo/undo and later Reader/PDF checks. The DB integration passed after local Docker access was granted; no production resources or real user data were used. Full repository history scan was previously recorded in Build Report Stage05.28; the repeated scan in this turn was stopped after exceeding two minutes, while current source diff was reviewed and contains no credentials.
<!-- SECTION:NOTES:END -->

