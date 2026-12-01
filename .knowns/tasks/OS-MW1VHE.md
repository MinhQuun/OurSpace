---
id: OS-MW1VHE
title: M02 — Authenticated Save Version API and private storage orchestration
status: done
priority: high
labels:
  - stage04
  - m02
  - variants
  - p0
  - api
  - storage
createdAt: '2026-12-01T15:23:33.882Z'
updatedAt: '2026-12-01T15:34:42.245Z'
completedAt: '2026-12-01T15:34:42.245Z'
timeSpent: 655
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md
---
# M02 — Authenticated Save Version API and private storage orchestration

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the next AC-M02-31..33 slice on top of migration 0152: authenticated bounded Save Version HTTP API, session/origin/rate-limit validation, strict current media version and recipe parsing, private storage source read, bounded Sharp transform, immutable reserved variant write, post-I/O ACL/version recheck through database finalize, exact retry behavior, and real PostgreSQL-backed HTTP tests. Keep the original immutable and do not claim desktop/mobile editor completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Unauthenticated, cross-origin, malformed, oversized, viewer, stale-version and revoked-editor requests fail closed without exposing private source bytes or storage keys.
- [x] #2 Owner/editor can save a validated variant using private storage and get the same result on exact retry; failed write or post-I/O revoke leaves no ready binary binding.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect media preview, upload runtime, storage abstractions, HTTP validation/rate limits, and existing media HTTP E2E patterns. Build authenticated save route/runtime around migration 0152 commands and image-variant renderer. Add focused HTTP/DB-backed desktop-mobile tests, run lint/typecheck/build and focused PostgreSQL E2E, then update report and commit/push separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented migration 0153 and authenticated bounded POST /api/media/variants, strict validation, dedicated budget, private source read, Sharp transform, immutable storage write, and final DB ACL/version recheck. Focused Vitest 7/7, PostgreSQL lifecycle integration 2/2, real local Postgres + Supabase Storage HTTP E2E 1/1 (including failed source read leaves no binary binding), lint/typecheck/build/requirements 11/11 all pass. Code 7502cbc6bc0b2888b30ac6ac5fe4bc42c6992ecb and Build Report 10df891432bd2f81ae3f3a95490a304cc97e87ae pushed and remote SHA verified. Variant list/read endpoints and UI are tracked separately.
<!-- SECTION:NOTES:END -->

