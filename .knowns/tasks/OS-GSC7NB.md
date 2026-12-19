---
id: OS-GSC7NB
title: Stage05.92 — implement non-destructive Simple template slot editing
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:04.398Z'
updatedAt: '2026-12-19T14:52:47.607Z'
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
- [ ] #1 Simple recognizes the individual photo and text slots of the approved template layouts. Advanced-only layers render read-only at the same position. Switching modes preserves every ID and payload.
- [ ] #2 A selected text slot supports collaborative editing and constrained typography with save, personal history and stale-draft protection. Unselected slots remain unchanged.
- [ ] #3 Replace Photo requires an authorized image and explicit confirmation. The versioned command retains slot identity, order and geometry, changes only its media usage atomically, supports safe replay and reversible history, and refuses stale, locked or unauthorized targets.
- [ ] #4 Authenticated desktop/mobile and database tests prove allowed and denied operations, Reader and PDF projection, collaboration and safe transitions. Independent review and exact-source Quality pass.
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
<!-- SECTION:NOTES:END -->

