---
id: OS-MJG8JT
title: Stage06.13 — M05 authorized search, structured export, and integration audit
status: todo
priority: high
labels:
  - stage06
  - M05
  - P0
  - search
  - export
  - integration
  - privacy
  - authorization
  - database
  - desktop
  - mobile
createdAt: '2026-12-21T04:09:21.902Z'
updatedAt: '2026-12-21T04:09:21.902Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D19
  - M05 D21
  - M05 CC-14
  - M05 CC-13
  - M05 BR-M05-38..44
  - AC-M05-65..75
---
# Stage06.13 — M05 authorized search, structured export, and integration audit

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete remaining P0 M05 discovery/portability requirements: authorized search and filters, structured export, and contract-level integration behavior with M03 Date Plan and M04 Activity. Protect linked private data and preserve timezone/recurrence.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Search and filters return only currently authorized Event/Anniversary data and do not leak private names, counts, previews or linked metadata.
- [ ] #2 Structured export contains authorized canonical M05 data, timezone, recurrence and exceptions, with private linked resources filtered by their own ACL; iCalendar remains P1.
- [ ] #3 M03 Date Plan and M04 Activity link/update/unlink flows use stable idempotent contracts, avoid duplicate Events, expose sync failure clearly, and preserve origin-owned status.
- [ ] #4 Fresh PostgreSQL/integration and desktop/mobile tests cover owner, invitee, unrelated, revoked access, repeat export/search and link/unlink failure/retry.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Read approved CC-13/14, D19/D21 and AC-M05-65..75; inspect M03/M04 contract boundaries and platform export conventions. Implement ACL-scoped search/export and real link sync/retry contracts. Add synthetic integration and responsive authenticated tests, then all gates.
<!-- SECTION:PLAN:END -->

