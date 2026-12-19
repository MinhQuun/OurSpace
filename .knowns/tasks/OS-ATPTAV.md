---
id: OS-ATPTAV
title: Stage05.95 — complete safe personal Undo for all core canvas changes
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:11.537Z'
updatedAt: '2026-12-19T14:26:31.973Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-21
  - AC-32
  - M01 §8.8
---
# Stage05.95 — complete safe personal Undo for all core canvas changes

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §§6.5/8.8 PB07 AC21 requires safe personal undo. Current CanvasHistoryKind only covers layout/transform/state/crop/delete. Add creation, text/typography/style/background histories while preserving peer edits, idempotent retry and deleted-target recovery; integrate newly added element operations. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Each session can undo and redo typography, shape style, sticker replacement and page backgrounds through authorized versioned commands. Unrelated collaborator fields are preserved.
- [ ] #2 Undo and redo creation or deletion of supported core elements with correct identity, order, media usage and provenance. Refuse unsafe reversal after another session changes the target.
- [ ] #3 Retain the exact command on ambiguous transport errors. Reject stale, unauthorized or deleted targets with a clear recovery path, protect local drafts and preserve existing layout, transform, state, crop, copy, image style and collaborative text histories.
- [ ] #4 Authenticated two-session desktop/mobile, API and PostgreSQL evidence proves safe propagation, conflicts, replay and revocation on final source. Independent review and Quality pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
PB-07 §6.5 and §8.8, AC-21. Keep per-editor-session history. Use existing authenticated Page and lease commands for undo and redo, preflight the specific fields affected, retain the original command and expected version on lost responses, and reject changed, deleted or unauthorized targets. First cover typography, shape style, sticker replacement and background (including M02 rechecks). Then support added elements and deletion by checking exact stored payloads and using authorized delete and restore receipts. Verify cross-tab propagation, concurrent field preservation, stale rejection, lost response replay, reload boundaries, text-specific Undo and the existing core operations on desktop and mobile. Independent review and final-source Quality are required.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
OS-ATPTAV local only over `a11ec892`. Added personal history for typography, shape style, sticker replacement and backgrounds using the existing versioned endpoints and field-specific comparisons. Intermediate browser checks caught case differences between HTML hex colors and stored uppercase values for shape fill and pattern backgrounds. Corrected both comparisons. Four focused unit tests and the authenticated two-session scenario passed on desktop and mobile (2/2). During forced response loss the same command ID replayed with only one version increment, a peer edit blocked stale reversal and reload cleared local history. Two sessions of one account were used. Creation/deletion, additional ACL cases, broader regressions, independent review and exact-source CI remain open. This work is excluded from the PB-01/03 presentation milestone.

OS-ATPTAV working tree over a66f6cc7. Typecheck and production build passed. Focused Vitest 8/8 passed for appearance and layer history, including version-specific capture, changed payloads, moved or missing layers and required receipts. Two authenticated desktop/mobile appearance runs passed on this build. The new creation and deletion browser checks, independent review and final CI remain open.

Local OS-ATPTAV over a66f6cc7. Both authenticated sessions observed the expected changes on desktop and mobile. Undo removed only the newly added sticker, shape or text, Redo restored the exact payload and order. Dropping a successful delete response and retrying used the original command ID, incremented the Page version once and restored the original content on Undo. Focused browser runs 2/2, lint, typecheck, build, 288 unit tests, 18 requirements and repository audit passed. Full M01 on a fresh synthetic database is running. Quality #724 is pending behind #723. Review, media and denial cases remain open.

OS-ATPTAV AC1 verified locally on the Canvas build over a66f6cc7. Fresh authenticated M01 passed 20 desktop and 20 mobile cases, two CI-only probes skipped. AC-40 delivered 40/40 within two seconds per browser, p95 198.29 ms desktop and 216.62 ms mobile. A separate strengthened Owner/Editor test then passed 2/2. Owner Undo refused to delete a new shape after the Editor changed its fill. Revoking the Editor after lease acquisition but before Undo reached the API denied the write and preserved both content and Page version. Prettier checks passed for six editor sources after formatting. Rebuilding for the complete two-account regression. Image placement history, independent review and exact-source CI remain open.

OS-ATPTAV AC2–3, PB-07 §§6.5/8.8, AC-21/32. Keep image removal on the M02 unlink path. Save the exact server payload and ordinal with the existing actor-bound 30-minute recovery row, restore only under the current lease after rechecking Page, media, variant and readership, and re-register one active usage in the same transaction. Record successful picker commands in the existing Page-local history. Refuse changed or locked images and preserve originals and existing grants. Test denial after access revocation, retries, payload order, active usage counts, source bytes, and desktop/mobile integration before acceptance.

OS-ATPTAV over a66f6cc7 through migration 0280. Formatting of six source files, lint, typecheck, 288/288 unit, 18/18 requirements, history scan and production build passed. Fresh M01 finished in 4.7 minutes with 20 desktop and 20 mobile passes including Owner/Editor Undo, revocation after lease acquisition, lost response replay and stale creation refusal. The two CI failure propagation probes were skipped locally. AC-40 delivered 40/40 within two seconds for each browser (p95 107.02 ms desktop, 211.21 ms mobile). Independent review and exact-source Quality remain pending. Separate local media recovery work on migration 0281 is excluded. Its first integration run denied the revoked audience but the historical count assertion failed after a second unlink of the same image. Rechecking by placement.

Separate uncommitted migration 0281 and test. PostgreSQL passed the page-media lifecycle integration on a fresh database in 17.474 seconds. The first image has two revoked links because it was restored once then removed again. The second has one. No active usage remains. The test checks both counts by placement, exact payload and order, unchanged source, single active usage after replay, rejection of another actor and revocation of reader access. Picker integration, the full database suite, review and exact-source CI remain pending. The PB-07 appearance and layer commit excludes the SQL and database test.
<!-- SECTION:NOTES:END -->

