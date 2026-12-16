---
id: OS-M35RJ0
title: Stage05.94 — co-edit every supported canvas text box without lost characters
status: todo
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:09.584Z'
updatedAt: '2026-12-16T08:23:22.961Z'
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

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-16 resumed Goal source audit: approved spec UC-M01-05/AC-26 requires concurrent edits of any supported text box without losing accepted characters. Current collaboration-editor.tsx materializes only Y.Text("page-title") and Y.Text("page-text"); advanced-layout-editor.tsx submitTextEdit still sends a whole-string leased mutation for arbitrary canvas text. This confirms the task's described functional gap; no completion claim. Implementing safely requires tracing authoritative persistence/generation/revocation and personal Undo paths, then synthetic DB and desktop/mobile concurrency tests. Docker is currently unavailable.


2026-12-16 resumed verification: Docker and PostgreSQL are running and reachable (local DB container healthy on 127.0.0.1:55432); the earlier environment blocker is resolved. The source gap remains: Yjs materializes only page-title/page-text, while advanced canvas text uses whole-string leased PATCH. Broader P0 implementation and concurrency/revocation/undo tests remain required.
<!-- SECTION:NOTES:END -->

