---
id: OS-4KF1T1
title: Stage05.32 — Crop Photobook image layers inside their frames
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - advanced-editor
  - image-crop
  - mobile
  - database
  - e2e
createdAt: '2026-12-07T10:00:13.220Z'
updatedAt: '2026-12-08T01:44:25.084Z'
completedAt: '2026-12-08T01:44:25.084Z'
timeSpent: 56591
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md
---
# Stage05.32 — Crop Photobook image layers inside their frames

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the approved PB-07/§6.5 image crop operation within an existing Photobook Page image frame. Preserve the M02 source media/variant and apply crop only to the Photobook element. Persist normalized crop state under current Book/Page ACL, Draft, lock, version, idempotency, audit and outbox rules. Render the same crop in editable canvas, Published Reader and permission-filtered PDF. Provide accessible desktop/mobile controls and real persistence/authorization tests.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner/active Editor can crop only an authorized unlocked image layer in a Draft Book/Page; Viewer, revoked/non-member, locked, stale-version and Published writes are denied without changing Page/media data.
- [x] #2 Crop state is normalized, finite, bounded and persisted with an exact idempotent command; altered replay conflicts. Image element/media/variant IDs, original bytes and M02 usage links remain unchanged.
- [x] #3 Crop controls are accessible on desktop and mobile; crop survives reload, realtime canonical materialization, publication/Reader and permission-filtered PDF with matching framing.
- [x] #4 Focused unit/HTTP/PostgreSQL tests and authenticated desktop/mobile E2E pass, including boundary values, retry, denial and source preservation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect current image element schema, layout/style/state commands, collaboration materialization, Reader/PDF rendering, and existing M01 test fixtures. 2. Add normalized, bounded crop state to a stable image element and a new authenticated/version-fenced/idempotent database command with least-privilege runtime grant; do not alter original media bytes or variant. 3. Add responsive crop controls and matching preview rendering in canvas, Reader and PDF; retain current crop across reload, collaboration and publication. 4. Add validation, HTTP/service/DB tests for valid bounds, exact and altered retries, stale/unauthorized/locked/Published denial, identity/source preservation and output parity; add desktop/mobile E2E. 5. Run focused DB and browser checks plus lint/typecheck/unit/requirements/build; review diff/secrets, update Build Report, commit and push to origin/master, verify remote SHA.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented the authenticated, version-fenced Photobook image crop command and accessible responsive editor controls; preserved source media identity/bytes and M02 usage links. Verified crop persistence in editable canvas, Reader and PDF, desktop/mobile E2E, full Vitest 38 files/193 tests, requirements 18/18, lint, typecheck, build (108 routes/pages), and PostgreSQL integration including Owner/Editor success, Viewer/revoked/locked/stale/Published denial, exact/altered retry, snapshot preservation. Synthetic data only.
<!-- SECTION:NOTES:END -->

