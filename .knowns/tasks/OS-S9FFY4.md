---
id: OS-S9FFY4
title: Stage05.41 — M01 owner move-to-Trash control
status: done
priority: high
labels:
  - stage05
  - m01
  - m10
  - p0
  - photobook
  - trash
createdAt: '2026-12-08T09:06:55.958Z'
updatedAt: '2026-12-08T09:12:44.070Z'
completedAt: '2026-12-08T09:12:44.070Z'
timeSpent: 0
fulfills:
  - BR-PB-017
  - AC-M01-14
  - AC-M01-15
---
# Stage05.41 — M01 owner move-to-Trash control

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Expose the approved M01 owner action to move a Photobook into recoverable Trash from the library. Use the existing authenticated lifecycle API, confirmation, expected-version fencing, and retry-safe command ID. Confirm that the entry leaves the active library and appears in M10 Trash with the 30-day recovery window.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Only the Photobook owner sees the move-to-Trash action; shared readers/editors cannot invoke or discover it as an owner capability.
- [x] #2 Moving to Trash requires confirmation, uses the existing authenticated same-origin lifecycle API with expected version and a stable retry-safe command ID, and removes the item from the active library on success.
- [x] #3 The M10 Trash list displays the item as a Photobook with its 30-day expiry and an available restore action until expiry.
- [x] #4 Focused authenticated UI/database tests cover owner authorization, confirmation, retry/conflict behavior, library disappearance, M10 Trash listing, expiry, and restore; lint/typecheck and related tests pass.
- [x] #5 M01 Trash rows are labeled Photobook, expose expiry and restore only until expiry, and cannot be manually purged before the 30-day retention boundary.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented the owner-only move-to-Trash action in the Photobook library and corrected M01 Trash labeling. M01 Photobook purge is disabled in the UI until expiry; restore remains available during retention. Authenticated desktop and mobile Playwright both passed against isolated database `ourspace_codex_test` with synthetic accounts, including 30-day expiry and restore. `npm run lint`, `npm run typecheck`, `npm test` (43 files/216 tests), and production build (108 routes) passed. Database authorization/retention/retry behavior is additionally covered by the focused M01 integration test from Stage05.40.
<!-- SECTION:NOTES:END -->

