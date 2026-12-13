---
id: OS-MDQ9DK
title: Stage05.86 — implement canvas element copy paste and duplicate
status: todo
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - clipboard
createdAt: '2026-12-12T14:37:13.663Z'
updatedAt: '2026-12-12T23:06:28.872Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §6.5
  - AC-16
  - AC-21
  - AC-72
---
# Stage05.86 — implement canvas element copy paste and duplicate

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Final independent audit at99224cd found approved M01 §2.4/PB-05/§6.5 core element copy/paste/duplicate absent; only Page duplication exists. Implement real authorized element duplication and an explicit copy/paste workflow preserving supported content, layout/style and linked-media authorization, stable new identity/idempotent retry, concurrency and publication isolation. Do not substitute Page duplication for element tools.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Advanced UI copies, pastes and duplicates supported text/image/sticker/shape elements with new stable IDs and preserved supported content/style/layout on desktop/mobile.
- [ ] #2 Server commands reauthorize source/destination and linked media, prevent unauthorized cross-Page copying and retain exact idempotency under retry/concurrent changes.
- [ ] #3 Personal Undo/Redo reverses only the inserted element without changing source elements or peer changes; published snapshots and original media remain unchanged.
- [ ] #4 Fresh PostgreSQL allow/deny/idempotency tests, authenticated desktop/mobile browser scenarios, required gates and independent review pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect existing Page duplication, element insertion/lease/history and media-sharing contracts. Implement server-owned source snapshot copying with explicit confirmed destination and source version fencing, fresh target ID/receipt, media ACL/link validation. Add a session-local structured element clipboard using source IDs/version (no raw secrets/system clipboard), explicit Copy/Paste/Duplicate controls and safe history for inserted target. Cover all supported types, real UI cross-Page copy, denied destination/source/media, same-command retry and peer preservation, then gates/review/commit.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Broader review confirmed additional image styling, selection presence, Simple slot replacement, arbitrary-text collaboration and personal-history gaps. Implement image styling before copying so copied elements preserve the complete supported property set. Clipboard scope remains required; no reduction to Page duplication or same-Page-only substitute.
<!-- SECTION:NOTES:END -->

