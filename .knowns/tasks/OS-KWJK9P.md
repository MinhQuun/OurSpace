---
id: OS-KWJK9P
title: Stage05.63c1 — fence text and typography persistence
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
  - database
createdAt: '2026-12-09T05:43:45.709Z'
updatedAt: '2026-12-09T05:44:00.400Z'
completedAt: '2026-12-09T05:44:00.400Z'
timeSpent: 0
parent: OS-R6FW5Z
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.4
---
# Stage05.63c1 — fence text and typography persistence

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Close the unfenced PostgreSQL boundary for edits to existing canvas text and typography, including runtime function ACLs and service token hashing. This is the database/service slice of OS-R6FW5Z; the user-facing Advanced Editor lease lifecycle remains under that task.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Runtime cannot execute legacy unfenced text or typography functions; only lease-token signatures are executable.
- [x] #2 Service validates canonical lease tokens and sends only SHA-256 digests to the database wrappers.
- [x] #3 Fresh PostgreSQL rejects wrong/missing/released leases and accepts valid updates plus same-command replay for text and typography.
- [x] #4 Focused service tests and fresh migration integration pass.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Completed 2026-12-09. Migration 0236 revokes runtime EXECUTE on legacy text/typography signatures and grants lease-hash wrappers; service validates/hash-only token forwarding. Fresh PostgreSQL lease integration passed for wrong-token denial, valid writes, idempotent replay, and old/new function privileges. Photobook service tests passed 28/28. Lint, typecheck, requirements (18/18), and production build (108 routes) passed. Focused direct text API smoke returned 201 with a valid synthetic session. Full editor conflict/rebase E2E remains in parent task OS-R6FW5Z.
<!-- SECTION:NOTES:END -->

