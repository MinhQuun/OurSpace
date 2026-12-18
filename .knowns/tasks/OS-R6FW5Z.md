---
id: OS-R6FW5Z
title: Stage05.63c — fence Photobook text and typography mutations with leases
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - object-lease
  - text
  - typography
  - e2e
createdAt: '2026-12-09T05:21:01.412Z'
updatedAt: '2026-12-12T04:19:46.531Z'
completedAt: '2026-12-12T04:19:46.531Z'
timeSpent: 8657
parent: OS-0R24VX
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.4
---
# Stage05.63c — fence Photobook text and typography mutations with leases

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Require a live session-bound element lease for edits to existing Photobook canvas text and typography. Preserve command receipts, Page version semantics, retryable unsaved drafts, and history behavior. Diagnose the full-editor E2E HTTP 503 seen while adding a new text element, and fix it if the failure is within M01 text creation/runtime wiring.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Text/typography database mutation boundaries require an active lease for the same authenticated actor/session, Page and element; legacy unfenced signatures are unavailable to the runtime role.
- [x] #2 Fresh PostgreSQL rejects missing/wrong/released leases and accepts valid updates plus same-command replay.
- [x] #3 The full editor's text-creation 503 is explained and fixed or explicitly isolated to a different verified blocker; focused desktop/mobile text and typography E2E plus validation gates pass.
- [x] #4 Text/typography Save and retry acquire, renew and release leases, forward only the lease token, and preserve unsaved drafts and the existing history behavior on denial.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect existing text and typography service, route, UI, and SQL mutation boundaries; isolate the E2E 503 first. Add additive lease-token SQL wrappers and revoke runtime access to the unfenced signatures. Forward lease tokens from save/retry and Undo/Redo while preserving drafts and command receipts. Extend fresh PostgreSQL negative ACL/token tests and desktop/mobile E2E, then run the required gates and commit/push this slice.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented additive migration 0236 with text/typography lease wrappers, legacy runtime EXECUTE revocation, service token hashing, and Save/retry UI acquire/renew/release. Fresh PostgreSQL focused lease test passes including wrong-token denial, valid edits and same-command replay for both mutation kinds. service.test passes 28/28; lint, typecheck, requirements (18/18), and build (108 routes) pass. The full Photobook E2E previously reached transforms but returned 503 at add text; logging identified a DatabaseUnavailableError whose mapped reason was not handled by addPageTextElement. Added reason mapping. A post-fix full E2E retry was interrupted during startup before reaching the text step, so this acceptance criterion remains open; do not mark the task complete until a clean E2E confirms it.



2026-12-09 follow-up: Added one bounded Page-version rebase for new text append and hardened the Page-version parser for positive safe integer strings. Text, typography and transform Save paths release their element lease before refresh (`onSaved`) so follow-up edits do not race a still-held lease. `npm run lint`, `npm run typecheck`, `npm run build` (108 routes), and Photobook service + ElementEditLeaseClient tests passed (32/32). Full-editor Playwright rerun is currently environment-blocked before the text step: media placement returns HTTP 503 and realtime reports disconnected; Docker daemon access is denied. No passing E2E is claimed for this rerun. Keep the task in progress until desktop and mobile editor flows reach the text/typography acceptance points in a working isolated test environment.

Follow-up acceptance completed on 2026-12-09: the editor text append uses up to two bounded latest-Page-version rebases with fresh command IDs; successful lease-backed layout/transform/state writes release leases transactionally. Current full Photobook editor E2E passed desktop/mobile (2/2), including append/edit/typography and layout save; focused PostgreSQL exclusive-lease/state integration passed 2/2; lint, typecheck, all unit tests (225), requirements (18), build (108 routes), and Python compile passed. Follow-up code is in ae2c2c78524a193117e4cea96dc675950bf85fe3 and pushed to origin/master; report/audit commits follow. No production/CI claim.

Individual acceptance 2026-12-12 on f1fec2a. AC1: inspected 0236 fenced text/typography wrappers, actor/session/Page/element lease binding and explicit legacy EXECUTE revocation; current schema migration preserves those routines. AC2: integration test test_m01_photobook_element_edit_leases_are_exclusive_and_authorized checks runtime privileges, wrong-token denial, successful persisted text/typography and same-command replay with a replacement token; general lease tests cover expired/released/session-bound tokens. AC3: fresh full desktop/mobile M01 run on f1fec2a passed 22/22, including new text POST201, text PATCH200 and typography PATCH200 with exact DB values and reload CSS. Original text-creation503 is resolved by mapped DatabaseUnavailableError and bounded append rebase. AC4: inspected submitTextEdit/submitTypographyEdit acquire, 5s renew, token-only request, release-before-refresh/finally, retained draft on denied/busy and retained command on ambiguous retry. Independent review through a35a17a and subsequent source confirmed; CI690 on084e444 passed complete gates. Current final-source CI691 and full PostgreSQL run remain stage-level gates, not claimed complete here.
<!-- SECTION:NOTES:END -->

