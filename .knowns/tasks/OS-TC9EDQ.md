---
id: OS-TC9EDQ
title: M02 — Owner-scoped Gallery Storage Dashboard
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - storage-dashboard
  - authorization
  - p0
createdAt: '2026-12-01T16:40:15.889Z'
updatedAt: '2026-12-30T00:24:51.476Z'
completedAt: '2026-12-01T16:51:33.444Z'
timeSpent: 666
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
fulfills:
  - BR-M02-041
  - AC-M02-64
---
# M02 — Owner-scoped Gallery Storage Dashboard

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the approved M02 Storage Dashboard with a clear owner-only scope. Report logical photo/video/asset counts, original bytes, ready variant/preview bytes, trash bytes, total stored bytes and recent uploads without exposing a partner's private data or inventing a quota. Do not claim the separate Export/Backup P0 work complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Only assets owned by the authenticated account contribute to the dashboard; shared assets owned by another account and their private byte totals are excluded.
- [x] #2 Photo/video/logical asset counts and original/variant/trash/total byte aggregates match the authorized database records, including deleted media as Trash scope without revealing other accounts.
- [x] #3 Recent uploads are owner-scoped and contain no storage coordinates, hashes, or private partner metadata.
- [x] #4 Desktop/mobile UI identifies the scope as “của tôi” and does not display an invented GB limit or quota.
- [x] #5 Authenticated API/service and PostgreSQL-backed tests verify owner allow, partner isolation, and trashed/variant accounting.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect approved ML-13 dashboard scope and current M02 binary, variant, trash, and UI contracts. Add a SECURITY DEFINER SQL read function keyed by the authenticated session, return only aggregates and a small owner-scoped recent-upload list, add an authenticated request-budgeted endpoint, then expose it from Gallery on desktop/mobile. Validate with PostgreSQL fixtures that include a foreign shared asset, private partner asset, originals, variants, and trash. Run lint/typecheck/unit, relevant DB/E2E tests and build; scan diff, commit/push code and report separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented migration 0158 with session-bound owner-scoped aggregates and dedicated rate-budget action, API, responsive Gallery dashboard, runtime grants, unit and PostgreSQL + private app E2E tests. Validation PASS: lint, typecheck, build, Vitest 14 files / 56 tests, requirements 11/11, migration/checksum, runtime provisioning, desktop/mobile E2E 2/2, staged secret heuristic scan no findings. Feature commit 826154c5e8406c5244ce76d63f37614e8f02c7a7 and Build Report commit a30ee3222257309ecfe4a77b2a7bdd23749badb8 verified on origin/master.

Đối chiếu 826154c5, a30ee322 và storage/dashboard.spec.ts. Dung lượng theo owner, original, variant, Trash, recent và deny của B được xác minh lại với PostgreSQL trên desktop/mobile. Không gán quota.
<!-- SECTION:NOTES:END -->

