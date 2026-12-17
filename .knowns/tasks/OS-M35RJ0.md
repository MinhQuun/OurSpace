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
updatedAt: '2026-12-17T07:19:17.696Z'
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
2026-12-16 resumed Goal source audit: approved spec UC-M01-05/AC-26 requires concurrent edits of any supported text box without losing accepted characters. Current collaboration-editor.tsx materializes only Y.Text("page-title") and Y.Text("page-text"); advanced-layout-editor.tsx submitTextEdit still sends a whole-string leased mutation for arbitrary canvas text. This confirms the task's described functional gap; no completion claim. Implementing safely requires tracing authoritative persistence/generation/revocation and personal Undo paths, then synthetic DB and desktop/mobile concurrency tests. Docker is currently unavailable.


2026-12-16 resumed verification: Docker and PostgreSQL are running and reachable (local DB container healthy on 127.0.0.1:55432); the earlier environment blocker is resolved. The source gap remains: Yjs materializes only page-title/page-text, while advanced canvas text uses whole-string leased PATCH. Broader P0 implementation and concurrency/revocation/undo tests remain required.



2026-12-17 resumed goal verification: GitHub API confirms local HEAD and `master` at `93ad442dc8abf41c063b360f98e8c67eef91d2e2`; no Quality run exists for that SHA. Rechecked open Stage05 inventory: 114 total, 97 done / 6 todo / 11 in progress (17 open). The code-intelligence index currently returns no symbols; shell search confirms Yjs still materializes only `page-title`/`page-text`, while Advanced `submitTextEdit` persists arbitrary canvas text as a whole-string leased mutation. No implementation or acceptance evidence added in this checkpoint. Exact-source CI is pending; the ego-browser GitHub page showed logged-out state despite the user's report of GitHub login and was handed back for user sign-in.
<!-- SECTION:NOTES:END -->

