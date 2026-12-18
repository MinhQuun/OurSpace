---
id: OS-M7BWAS
title: Stage05.64j — confirm and restore a selected owner publication
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - publication-history
  - restore
  - confirmation
  - e2e
createdAt: '2026-12-10T01:45:39.692Z'
updatedAt: '2026-12-11T09:25:01.766Z'
completedAt: '2026-12-11T09:25:01.766Z'
timeSpent: 1200
fulfills:
  - M01 PB-11
  - UC-M01-12
  - P0-M01-08
---
# Stage05.64j — confirm and restore a selected owner publication

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 PB-11 / UC-M01-12 / P0-M01-08. Finish the owner UI for restoring a publication into a new Draft state. Present the selected publication and compare summary, require an explicit confirmation that current Draft edits will be preserved as history and collaborators will reconnect, submit the version-fenced idempotent restore, and report success or actionable authorization/conflict errors. Cover desktop and mobile against synthetic PostgreSQL without mock completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 History/preview exposes a restore action only to the active Book owner and the restore interface identifies the selected publication version and timestamp.
- [x] #2 Before submission, the owner receives an explicit confirmation explaining that current Draft state is preserved as revision history, the selected publication becomes the new Draft, and collaborators must reconnect; cancel performs no write.
- [x] #3 Confirmation submits a fresh commandId and the exact current Book version; success refreshes the Book/history and shows an accessible completion status.
- [x] #4 Stale-version, authorization, rate-limit, and unavailable responses leave the editor data intact and show actionable errors without claiming success.
- [x] #5 Playwright exercises the real UI and authenticated APIs on desktop and mobile against a fresh synthetic PostgreSQL database, including cancel/no-write, successful restore, history preservation, and stale/conflict handling.
- [x] #6 Restoration cannot be confirmed while local collaboration or Canvas edits are unsaved; the UI explains that the owner must save or discard them first.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Owner publication restore UI added explicit accessible confirmation, no-write cancellation, fresh detail version read immediately before the CAS restore, and actionable conflict/denial/rate-limit errors. The real desktop/mobile PB-11 Playwright regression passed 2/2 against a fresh synthetic PostgreSQL database; it proves cancellation has no write, an injected concurrent Book version bump returns 409 without revisions, retry succeeds, before_restore and restore revisions are stored, current Draft title is preserved in history, and publication rows remain immutable. Unit suite 230/230, focused Photobook HTTP/service 59/59, lint, typecheck, and production build (109 routes) passed. The E2E fixture now deletes its historical Page through the real recovery function. Disposable database was removed.

Final desktop/mobile E2E also held an actual collaboration WebSocket update in flight and proved the restore action stays disabled with a clear save/discard status until the update is replayed and persisted. The complete PB-11 browser test passed 2/2 after this unsaved-edit guard was added.

Individual AC review found that the history list shows the timestamp, but the selected preview and restore confirmation identify the version only. Reopen AC1. Pass the selected milestone's published_at into the confirmation and assert its exact timestamp against the older publication in the real PB-11 desktop/mobile regression.

Individual acceptance completed at pushed 2b39a3f. AC1: owner-gated history passes selected published_at into restore confirmation; live PB-11 now asserts a visible time element with the exact older publication timestamp. Both desktop (2.5s) and mobile (3.3s) passed in the current run. AC2: confirmation explains preserved prior Draft and collaborator reconnect, and cancellation leaves revision count unchanged. AC3: restore fetches the latest Book version then POSTs a fresh commandId, refreshes on success and renders status. AC4: inspected distinct 409, 403/404, 429, unavailable and connection-error paths, retaining editor data. The real stale-version test asserts 409 with zero new revisions. AC5: real HTTP/UI then succeeds with one Book-version increment, before_restore/restore evidence and unchanged publication count. AC6: held WebSocket updates disable the restore action until persisted, and both restore controls are disabled while hasUnconfirmedChanges. Environment credentials were synchronized with explicit user permission before this successful rerun.
<!-- SECTION:NOTES:END -->

