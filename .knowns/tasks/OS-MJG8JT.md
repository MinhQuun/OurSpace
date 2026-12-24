---
id: OS-MJG8JT
title: Stage06.13 — M05 authorized search, structured export, and integration audit
status: done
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
updatedAt: '2026-12-24T02:06:40.608Z'
completedAt: '2026-12-24T02:06:40.608Z'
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
- [x] #1 Search and filters return only currently authorized Event/Anniversary data and do not leak private names, counts, previews or linked metadata.
- [x] #2 Structured export contains authorized canonical M05 data, timezone, recurrence and exceptions, with private linked resources filtered by their own ACL; iCalendar remains P1.
- [x] #3 M03 Date Plan and M04 Activity link/update/unlink flows use stable idempotent contracts, avoid duplicate Events, expose sync failure clearly, and preserve origin-owned status.
- [x] #4 Fresh PostgreSQL/integration and desktop/mobile tests cover owner, invitee, unrelated, revoked access, repeat export/search and link/unlink failure/retry.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Stage 06.13 • CC-14/17, D21, AC-M05-61..63/72. Build bounded search and on-demand JSON export from the authenticated Event and Anniversary projections. Re-check Event, participant, reminder and source permissions per request. Exercise composed filters, exceptions, repeat downloads, grants and revocation on fresh PostgreSQL, desktop and mobile. Track calendar location and settings separately in OS-R1V96H. Keep the integration AC open until M03/M04 sync and retry are covered.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-22 • 06.13 on base fc03b5af. Added authenticated bounded search and JSON export with fresh ACL decisions for Event, Anniversary, recipients and linked resources. Migration 0302 resolves moved identities and applies scoped edits on continuation days. Search desktop and Pixel 7 passed 2/2 on synthetic ourspace_m05_search_cbaacc8579d8, including moves before series start and ±2 years, entire-series edits from a future occurrence, repeat export, M04 and Event revocation. Awaiting re-review. Location, M06/M08 filters, Calendar assignment and full M03/M04 sync/retry remain open. No full AC claimed.



M05 06.17 verification refresh on source `7d200f2c64524dda6ec49d9fc65053f88bb9930a`: migration 0302 search and JSON export return ACL-filtered Event/Anniversary projections and authorized M03/M04 links; export retains timezone, recurrence rule and exceptions. `e2e/couple-calendar/search.spec.ts` covers owner/partner isolation, private Event and anniversary hiding, source grant and revoke, repeated filtered search/export, recurrence exception and timezone. `e2e/couple-calendar/source-links.spec.ts` plus `test_m05_source_link_requires_both_acls_is_idempotent_and_unlinks_without_deleting` cover event+source ACL, outsider denial, idempotent link/unlink retry and independent source/Event preservation on desktop and Pixel 7. Full authenticated Calendar suite passed 14/14 on the pushed source and fresh synthetic DB. AC 1,2,4 checked. AC 3 remains open: there is no M03/M04 source-driven update, conflict resolution or visible sync failure/retry contract.



2026-12-24 local final-source verification on base `794bae493c274a8533254ebea89e62309a49d192`: lint, typecheck, Vitest 354/354, requirements 18/18, targeted PostgreSQL M05 18/18 and production build 122 routes passed. Fresh synthetic `ourspace_m05_stage6_final` ran authenticated Calendar desktop/Pixel 7 E2E 38/38. Full repository `test:db` was stopped by user request due runtime and is not claimed. Migration 0320 adds the M05-owned propose/apply/keep/confirm source schedule contract with pending/conflict state and event history; `test_m05_source_schedule_sync_conflicts_pending_permissions_and_replay` proves idempotent replay, stale version/source rejection, pending/conflict fencing, permissions and frozen-space denial while preserving origin resource rows. `test_m05_cross_module_contracts_ownership_roles_and_disconnect` proves M03/M04 link idempotence, no duplicate Event, stale M06/M08/M09/M02 link denial, M10 check rejection and origin resource status/version preservation. Authenticated `source-links.spec.ts` covers M03/M04 scheduling conflict UI/sync resolution and `contracts.spec.ts` covers allow/deny contracts on desktop and Pixel 7. Live M03/M04 app modules are absent from this checkout; verification is contract-level against their resource rows.
<!-- SECTION:NOTES:END -->

