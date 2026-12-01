---
id: OS-9C0CGD
title: Stage04 — Album media reorder HTTP endpoint
status: done
priority: medium
labels:
  - stage04
  - m02
  - http
  - reorder
createdAt: '2026-12-01T11:15:27.275Z'
updatedAt: '2026-12-01T11:17:48.390Z'
completedAt: '2026-12-01T11:17:48.390Z'
timeSpent: 0
---
# Stage04 — Album media reorder HTTP endpoint

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Expose the verified database reorder command through an authenticated, origin-checked and budgeted API; strictly validate versioned order payloads, route to the aggregate command and cover behavior with real two-account HTTP tests.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 PATCH /api/media/album/media enforces same-origin/session authentication, request budget and strict bounded JSON payload; unauthorized and malformed requests do not mutate order.
- [x] #2 Server validates UUIDs, version and unique IDs, invokes reorder command and maps permission/stale conflicts to 403/409; exact retries remain idempotent.
- [x] #3 Real HTTP integration proves order changes, stale/duplicate rejection, retry, no private-media disclosure; lint/typecheck/build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Route PATCH through AlbumService.reorder using the existing media_album_update budget, origin/session checks and no-store response. Validate a bounded body and exact field set, IDs, version and duplicate IDs before SQL. Extend real HTTP regression with order update/retry, stale and invalid payload, and authorization. Run E2E, lint, typecheck, build, diff and secret audit; commit/push with report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Pushed 3e1593bf12424387fef8d9399bf817be387c2f52; exact origin/master SHA verified. Real HTTP E2E 1/1 PASS29.9s; lint/typecheck/build PASS. Desktop/mobile reorder controls remain a separate next task.
<!-- SECTION:NOTES:END -->

