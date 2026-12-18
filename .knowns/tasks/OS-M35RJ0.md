---
id: OS-M35RJ0
title: Stage05.94 — co-edit every supported canvas text box without lost characters
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:09.584Z'
updatedAt: '2026-12-18T01:59:44.872Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-26
  - M01 UC-05
---
# Stage05.94 — co-edit every supported canvas text box without lost characters

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §8.2 UC05 AC26 covers any supported text box. Current Yjs only materializes page-title/page-text; Advanced submitTextEdit is a whole-string leased PATCH. Extend authoritative collaboration to each stable text element, with concurrent character merge, revocation/generation fencing and personal text undo. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Trace M01 §8.2/UC-05/AC-26 and the existing Yjs document lifecycle, authoritative PostgreSQL persistence, element lease/revocation/generation fences, and per-editor Undo history. 2. Add stable-ID Y.Text collaboration for every supported Advanced canvas text element, persist merged content through an authorization-fenced server command, and keep per-session pending/save feedback truthful without weakening existing element permissions. 3. Preserve independent text Undo/Redo and isolate concurrent text boxes/elements; reject deleted, locked, revoked, stale-generation, or unauthorized targets without leaking text. 4. Add synthetic PostgreSQL/WebSocket tests for two independent sessions, character-level merge, conflict/retry, same-account sessions, revocation/generation loss, deletion, persistence/reconnect, and personal Undo. 5. Add authenticated desktop/mobile E2E; run focused plus full required Stage 05 gates; obtain independent review and exact-source CI before closing. Commit only scoped M01 code/tests and the required report checkpoint; leave M05 and pre-existing CSS edits untouched.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Current M01.94 implementation for OS-M35RJ0 (2026-12-18): migrations 0272–0273 and per-element Yjs collaboration for supported canvas text boxes are in source/test commit dea02042de909fba7743f5977e18fa58858d9f4a. PostgreSQL/WebSocket durability, generation fencing and revocation passed 2/2; authenticated two-session desktop/mobile E2E passed 2/2 on synthetic DB ourspace_stage05_canvas_20261217_01, covering concurrent character merge, persistence, personal Undo/Redo and revoke denial. AC-40 passed 40/40 samples under two seconds (p95 desktop 205.24 ms, mobile 223.47 ms).

Follow-up test commit 1aed3a142db54980eed3fd7a77d2832d0c24c803 adds denial probes for locked/deleted text, >10,000-character updates and fresh epoch after restore. Synthetic PostgreSQL/WebSocket test passed 1/1; npm run lint passed. Docs-only current master checkpoint b84f7f83a2609ae50b4030589b75fc0e26d0479e leaves the 1aed source/test tree unchanged; GitHub API confirms master at b84f7f83.

Quality #711 (run 50202063706) completed SUCCESS on docs-only dd62baeceddbb9269b102b5771eac3b8d44f9a44, whose source/test tree is dea02042. It does not cover follow-up test 1aed3a14. Exact-source Quality CI for current master and independent review of M35 remain pending. Keep task in progress until both and its acceptance evidence are complete. Stage 05 remains in progress with other P0 tasks and review items open.
<!-- SECTION:NOTES:END -->

