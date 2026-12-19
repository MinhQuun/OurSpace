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
updatedAt: '2026-12-19T14:06:12.087Z'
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
- [ ] #1 Each session can undo and redo typography, shape style, sticker replacement and page backgrounds through authorized versioned commands. Unrelated collaborator fields are preserved.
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
<!-- SECTION:NOTES:END -->

