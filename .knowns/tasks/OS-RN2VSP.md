---
id: OS-RN2VSP
title: M02 — Provide access-safe Media Asset Picker API
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - asset-picker
  - authorization
  - p0
createdAt: '2026-12-01T16:53:09.776Z'
updatedAt: '2026-12-01T17:04:58.161Z'
completedAt: '2026-12-01T17:04:58.161Z'
timeSpent: 682
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - BR-M02-010
  - BR-M02-026
  - AC-M02-41
---
# M02 — Provide access-safe Media Asset Picker API

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Expose an M02 Gallery picker projection for future M01 consumers by combining the existing ACL-filtered Gallery page with ready variants. Keep all media and variant reads under current M02 permission checks, return reference identifiers and safe metadata only, and never copy originals or expose storage coordinates. This task covers the M02 provider contract only; M01 editor integration remains open because no M01 source module exists yet.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authenticated picker results contain only current ACL-readable, non-trashed M02 media and current ready variants.
- [x] #2 Picker supports bounded keyset pagination and title/type/album filters using existing M02 Gallery search semantics.
- [x] #3 Output contains stable media/variant IDs and permitted metadata only; it exposes no bucket, object key, storage URL, SHA-256, or inaccessible consumer names.
- [x] #4 A direct attempt to request variants for an unreadable or revoked media reference returns an empty or indistinguishable denied result; revoked data does not appear on the next picker request.
- [x] #5 PostgreSQL-backed HTTP tests cover owner, shared viewer, foreign private, revoked share, trash, variants, and desktop/mobile picker behavior if a consuming UI is available.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect current M02 authenticated list/detail/variant contracts and approved PB-09/M02 provider obligations. Build an API projection on the existing ACL-filtered page query and ready-variant SQL function so no new authorization shortcut or raw table grant is introduced. Validate current/revoked/foreign/trash scenarios against PostgreSQL, preserve keyset/filter semantics, and test no storage coordinates leak. M01 module/consumer integration remains a separate later task; do not claim PB-09 complete in this provider slice.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented and pushed M02 Picker provider in bc97a668f21a6198f809ecddc23e867e28813a09; Build Report committed/pushed as 68eee800c53b2cd114de62349152572add56e902. Migration 0159 applied and explicit runtime grant/budget provisioned. Validation: lint, typecheck, production build, Vitest 15 files/58 tests, requirements 11/11; authenticated PostgreSQL HTTP E2E assertions passed 1/1 across owner/private, shared viewer, revoked grant, Trash, ready variant, and input/auth/safe projection. Playwright runner needed interruption after displaying test pass because Windows did not exit its local next start child; report records the non-clean runner status. M01 consumer UI/usage registration is not part of this provider task and remains open.
<!-- SECTION:NOTES:END -->

