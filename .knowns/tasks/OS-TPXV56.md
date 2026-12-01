---
id: OS-TPXV56
title: M02 — Define safe persisted variant lifecycle
status: done
priority: high
labels:
  - stage04
  - m02
  - variants
  - p0
  - authorization
createdAt: '2026-12-01T15:10:47.372Z'
updatedAt: '2026-12-01T15:23:19.936Z'
completedAt: '2026-12-01T15:23:19.936Z'
timeSpent: 744
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
---
# M02 — Define safe persisted variant lifecycle

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add the PostgreSQL model and security-definer commands that reserve, finalize, list, and resolve derived image variants. Match M02 ML-08 and AC-M02-31..33: original binary stays immutable, recipe/provenance is retained, read/edit access is checked per asset, exact retries are idempotent, stale version/revoked permission cannot publish a variant, and incomplete binary writes are never readable. This database slice does not claim the complete Save Version HTTP/UI flow.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Migration creates durable variant provenance and a binary binding in the owning media resource without modifying the original or existing references.
- [x] #2 Reserve/finalize/read/list functions enforce current edit/read ACL, active media state, expected media version, safe state transitions and immutable command identity.
- [x] #3 Exact retry resumes the same pending variant and storage coordinates; changed payload conflicts; only ready variants resolve for read.
- [x] #4 Real PostgreSQL tests cover owner/editor/viewer, private asset, stale version, revoke during pending, retry, failed finalization and source/variant separation. Build Report leaves full editor P0 open.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect migration/revoke/grant conventions and media ACL/edit functions. Add migration 0152 with media_variants and binary purpose support plus narrowly scoped SECURITY DEFINER commands. Update runtime grants and migration checksum expectations. Add real DB tests for state/idempotency/ACL invariants. Run migration validation, focused PostgreSQL tests, lint/typecheck/build; then update Build Report and commit/push separately. Keep route/UI integration for a following task.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Completed migration 0152, explicit runtime grants and two real PostgreSQL integration tests. Migration/runtime provisioning, lint, typecheck, production build, requirements tests and diff check pass. Implementation 1fe3102997a6d3bd6008064df9eeaa99aaa20077 and report 6d915f28f96877443390440222c4fc49144998ad are pushed and exact remote master SHA verified. Full HTTP/storage/UI editor flow remains a separate task.
<!-- SECTION:NOTES:END -->

