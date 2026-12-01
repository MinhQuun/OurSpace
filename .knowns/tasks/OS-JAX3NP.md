---
id: OS-JAX3NP
title: M02 — Create durable ACL-bound media export requests
status: done
priority: high
labels:
  - stage04
  - m02
  - export
  - authorization
  - p0
createdAt: '2026-12-01T23:40:23.477Z'
updatedAt: '2026-12-01T23:54:37.246Z'
completedAt: '2026-12-01T23:54:33.946Z'
timeSpent: 844
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
---
# M02 — Create durable ACL-bound media export requests

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the first complete server-side slice of M02 media export jobs. Add a durable export-request record that captures a strict bounded asset/album scope without storage coordinates or private metadata, requires current authenticated M02 Download/Export authority before accepting a request, binds retry IDs to an immutable request fingerprint, and exposes only the caller’s own request status. Keep jobs truthfully queued/pending until a real artifact processor exists; never mark an unprocessed request complete. This is a subtask of Stage04; it does not claim AC-M02-54..56 complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The database persists a bounded M02 export request with actor, immutable selection/scope, command idempotency, and truthful pending status; no raw storage key, access token, or export bytes are stored in request metadata.
- [x] #2 Only a current authenticated actor with owner or explicit canDownload rights for every selected item can create the request; reject private, trashed, inaccessible, malformed, duplicate, or oversized selections without revealing which foreign object exists.
- [x] #3 Idempotent retry with the same command and identical fingerprint returns the original request; reusing the command with different input conflicts.
- [x] #4 Authenticated list API exposes only the caller’s own safe status/scope/timestamps and never returns another account’s jobs or a completed/downloadable result before processing.
- [x] #5 Focused unit/integration tests cover allow/deny, private default, revocation/retry, isolation, and truthful pending state; lint, typecheck, relevant tests, requirements tests, and build pass.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented migration 0161/0162 with durable actor-scoped M02 export requests, idempotent command receipts, per-item Download authorization, private queued status, request/list budgets, and restricted runtime grants. Added same-origin authenticated GET/POST /api/media/export plus bounded request validation and safe actor-only listing. Validation: HTTP unit tests 5/5; focused PostgreSQL migration integration 1/1 on a fresh random test DB; lint, typecheck, Vitest 17 files / 65 tests, requirements 11/11, production build, Python compilation, and runtime provisioning PASS. `npm run db:migrate` against the pre-existing local `ourspace` database currently detects a checksum mismatch for migration 0161 after its post-apply function body was revised; no database history or data was rewritten. Fresh database migration/test passed. Export workers/artifact delivery/UI remain separate open slices; no M02 P0 completion claimed.
<!-- SECTION:NOTES:END -->

