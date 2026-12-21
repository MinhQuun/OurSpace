---
id: OS-GSC7NB
title: Stage05.92 — implement non-destructive Simple template slot editing
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:04.398Z'
updatedAt: '2026-12-21T01:24:19.677Z'
completedAt: '2026-12-21T01:24:19.677Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-20
  - M01 PB-06
---
# Stage05.92 — implement non-destructive Simple template slot editing

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB-06 §§6.3/6.6 UC02/08 AC20 require individually editable template text/photo slots and Simple formatting. Current Simple edits only one title/body; media append/remove is not Replace Photo. Implement real photo slots and identity-preserving replacement with ACL confirmation, per-slot text editing and preservation of all Advanced elements. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Simple recognizes the individual photo and text slots of the approved template layouts. Advanced-only layers render read-only at the same position. Switching modes preserves every ID and payload.
- [x] #2 A selected text slot supports collaborative editing and constrained typography with save, personal history and stale-draft protection. Unselected slots remain unchanged.
- [x] #3 Replace Photo requires an authorized image and explicit confirmation. The versioned command retains slot identity, order and geometry, changes only its media usage atomically, supports safe replay and reversible history, and refuses stale, locked or unauthorized targets.
- [x] #4 Authenticated desktop/mobile and database tests prove allowed and denied operations, Reader and PDF projection, collaboration and safe transitions. Independent review and exact-source Quality pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
OS-GSC7NB, PB-06 §§5.8/6.3/6.6, UC02/08, P0-M01-03 AC-20. Identify template-created text and photo slots by stable element identity, without treating arbitrary Advanced rectangles as photo slots. Provide a compact Simple view using the shared Page projection, text collaboration and versioned typography commands. Make non-slot layers read-only and preserve all layout and identity when switching modes. Add a server-side photo substitution command with an element lease, Page version, idempotent receipt, active-reader and media/variant checks, original preservation, explicit confirmation and atomic M02 usage changes. Reuse the authorized picker, keep session history and report stale or denied changes. Cover template creation and replacement, concurrent edits, permissions and revocation, protected layers, Reader and PDF output, desktop and mobile. Keep the task open until independent acceptance and final-source Quality.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Catalog and Page inspection confirms the ten starter templates define photo placeholders as rectangles, alongside separate text layers. The legacy body editor excludes canvas text. The picker currently appends or removes images. Slot identity and non-destructive editing need implementation. No AC closed.

OS-GSC7NB preliminary local work outside the image-history milestone. Three Vitest cases passed for stable slot identity after reordering across all ten templates, preserved numbering after replacement or deletion, and refusal of unmarked, duplicate or mismatched IDs. The new helper has no UI effect until server metadata and the editor are integrated. No acceptance criterion closed.

Local migration 0281 rerun. The long desktop Book scenario timed out at image removal after PDF. The rendered editor reported that another session was editing the layer. Added explicit checks for an active database lease and the acquire response before waiting for the unlink. Separately, PB-06 SQL in a rollback-only experiment mapped four template constructors, preserved neighboring text, handled duplicate placement, Undo and Redo, and retained exactly one active usage. No template migration deployed or acceptance claimed.

OS-GSC7NB local work outside 0281. A separate database migrated through 0282. The service, API route and slot helper passed typecheck, with 59 tests passing across the service and slot suites. Confirmed replacement and reversal accept a version and a lease. The service rejects unconfirmed or mixed inputs and arbitrary layout fields. A rolled-back smoke test confirmed duplicate request handling, Undo, Redo and one active media usage. User interaction and expanded access-denial cases remain pending. No AC closed.

OS-GSC7NB local checkpoint. The integrated Simple editor passed npm run typecheck. MigrationIntegrationTests.test_m01_template_slot_changes_are_atomic_and_recheck_access passed on an isolated database. It checks replay, Undo, Redo, preservation of neighboring text, one active placement and rejection of missing leases, unconfirmed input, invalid variants, locked or unmarked layers, stale revisions, changed replay payloads and Redo after a new reader lacks image access. The denied Redo left the placeholder, grants and usage unchanged. Granting access allowed the same reversal. Full PostgreSQL and browser checks remain pending. No AC closed.

OS-GSC7NB. First desktop run showed zero of three slots because read_photobook_source omitted the marker. Migration 0283 projects the marker only to Draft editors. A targeted PostgreSQL rerun confirmed that an unreadable image leaves a null slot and preserves adjacent numbering. After 0283 the authenticated desktop and mobile test passed 2/2 on the first editor build. The test checks three slots, an extra Advanced layer, a mode round trip, text save, personal Undo and Redo, font size, cancellation, replay after an intentionally dropped acknowledgement, a second photo, Undo and Redo, reload, Reader rendering and PDF markup. The image bytes are synthetic. The database showed one active usage and one version increment per change. Local follow-up allows multiple null slots. Full regression after that follow-up and concurrent editing remain pending.

OS-GSC7NB. Updated the editor to retain the typography baseline captured at first edit and offer an explicit discard and reload action. Typecheck and build passed. The expanded authenticated scenario passed on desktop and mobile (2/2). A second editor observed text edits and personal Undo and Redo in the selected slot. A stale size of 27 could not overwrite the peer’s saved size of 29. Discard refreshed the baseline and an explicit new edit succeeded. Selecting an image the other editor could not read returned 403 and left Page content and version intact. After explicit test grants, confirmed substitution, lost-response replay, Undo, Redo, reload, Reader and PDF checks passed. Full regression and independent acceptance remain open.

OS-GSC7NB over 37ab01fa. Simple mode now restricts Canvas history to photo and typography changes on accessible slots. npm run typecheck, npm test (292 tests across 52 files), npm run test:requirements (18), repository history scan and npm run build passed. npm run lint found one unused fixture variable in PB-08. Removed that binding and reran lint successfully. Full authenticated M01 started on a fresh database migrated through 0283. The full PostgreSQL run began on 0282 and the additional Draft projection on 0283 passed its separate targeted integration test. No CI result or independent approval claimed for this work.

OS-GSC7NB. Review of both duplication functions showed they assigned fresh element IDs while retaining the old slot array. The Page copy also lacked its own slot usage. Migration 0284 remaps recorded slots to copied IDs in the original template order and registers a separate, permission-checked usage for each filled Page slot. The extended integration test passed on an isolated database after reordering the source layers, duplicating the Book and the Page, and replacing the copied image variant. The original variant and live usage were unchanged. This brings the explicit milestone path list to 27. Full regression on the new migration remains pending.

OS-GSC7NB. Local AC1–3 supported by ten catalog layouts, explicit per-slot markers, read-only Advanced layers, desktop and mobile two-editor text, stale typography refusal, private media 403, confirmed replacement, replay, version checks, locked-layer denial and reversible usage links. On a fresh database through 0283, all 42 ordinary M01 cases passed (21 desktop and 21 mobile, two intentional CI-only probes skipped, 5.3 minutes). Both AC-40 samples delivered 40/40 updates within two seconds with desktop p95 212.43 ms and mobile p95 214.68 ms. The additional 0284 copy tests passed separately. AC4, independent review, 0284 full regression and exact-source Quality remain open.

OS-GSC7NB. Fresh synthetic Database through 0284, 21 desktop and 21 mobile M01 cases passed with only the two CI failure-propagation probes skipped (5.5 minutes). Both AC-40 samples delivered 40/40 changes within two seconds with desktop p95 215.74 ms and mobile p95 222.32 ms. Authenticated two-session coverage includes retrying a layout after changing selection and replaying a transform with a fresh lease, preserving the other layer for REV-0034 and REV-0036. The database regression for REV-0035 is in the M01 rerun. Existing finding statuses are unchanged. Quality #726 on 37ab01fa has passed Photobook and Diary browser checks and is running auth HTTP checks. PB-06 is local and still needs review and its own Quality run.

OS-GSC7NB. npm run test:db exited 0, 117 PostgreSQL tests passed in 1354.811 seconds. The two-client M01 WebSocket probe persisted two updates, reconnected successfully, blocked stale and revoked writes, and denied locked, deleted or oversized text and unauthorized roles. This run started with 0282 before the Draft and duplication migrations were added. It is recorded separately from the rerun of all M01 database cases started on 0284. Independent review and Quality for the template milestone remain pending.

OS-GSC7NB over verified 37ab01fa52c877289d3185cc138cf9ff63ba3a19. python scripts/integration_db.py -k test_m01_ passed 41/41 through 0284, including both duplicate commands, the live media checks, session expiry after lock wait (REV-0035) and both WebSocket probes. Full M01 on fresh 0284 passed 21 desktop and 21 mobile with only the two dedicated CI probes skipped. Layout and transform retry regressions passed on both projects. For safety, existing Pages without server-recorded template IDs keep their Advanced controls and show no inferred editable slots. No existing finding disposition changed. Only 27 explicit milestone paths are intended, including the five reports and Knowns history. The user’s calendar, runtime, CSS and memory changes remain outside this checkpoint. The staged message uses Stage 05.92, M01 PB-06, P0-M01-03, AC-10/20 and OS-GSC7NB. AC4 requires independent review and a run on the resulting SHA.

OS-GSC7NB. Pushed 1b8f37b7da557b2c4feb42b5f4a75439bb397eea to origin/master. Local HEAD, remote tracking ref and GitHub master matched. Checked the exact subject `feat(m01): edit template text and replace photos in place`, standalone `Stage: 05.92` and `Related: M01 PB-06 / P0-M01-03 / AC-10/20 / OS-GSC7NB` after commit. Verified all 27 paths, including the five reports. All eight unrelated paths stayed out. The previous ego-browser workspace was no longer available. Quality for this SHA awaits dispatch from a new authorized workspace. No approval or finding changes.

OS-GSC7NB. Used ego-browser to dispatch Quality manually on master. GitHub returned [run #727](https://github.com/MinhQuun/OurSpace/actions/runs/50529085558), workflow_dispatch, queued with head SHA 1b8f37b7da557b2c4feb42b5f4a75439bb397eea. The task remains in progress. No task closure or independent acceptance claimed.

[Quality #727](https://github.com/MinhQuun/OurSpace/actions/runs/50529085558) completed successfully via workflow_dispatch on master at `1b8f37b7da557b2c4feb42b5f4a75439bb397eea`. GitHub reported the verify job succeeded, including the PostgreSQL suite, Photobook and Diary browser tests, isolated recovery, sharing, authentication and cleanup. This verifies PB-06 through 0284. AC4 and task OS-GSC7NB remain open for independent acceptance on the integrated code. The subsequent Diary implementation through 0286 requires its own run.

Independent read-only review on exact source 7234373a accepted the Simple template implementation. Reviewed stable slot bindings, media/text substitution, current audience/lease/version guards, Advanced-layer preservation and Reader/PDF projection. PostgreSQL, authenticated E2E and Quality #728 passed. Remaining AC satisfied.
<!-- SECTION:NOTES:END -->

