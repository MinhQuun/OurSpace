---
id: OS-9QDVS2
title: Stage04 — Preserve original filename separately from media title
status: done
priority: high
labels:
  - stage04
  - m02
  - metadata
  - upload
createdAt: '2026-12-01T12:10:02.771Z'
updatedAt: '2026-12-01T12:25:22.234Z'
completedAt: '2026-12-01T12:24:57.461Z'
timeSpent: 0
---
# Stage04 — Preserve original filename separately from media title

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Acceptance Criteria:
- Upload stores a validated, bounded original filename separately from the mutable media title; it is never used as storage path or resource identity.
- Finalization persists it atomically with media creation; retry does not change it.
- Authorized media detail exposes originalName and Viewer presents it distinctly from the editable title.
- Title edits never alter originalName, and a user without media access cannot read it.
- Unit/database/browser tests plus lint, typecheck, build pass; commit is pushed and Build Report records the checkpoint.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented in 029f21e (`feat(m02): preserve original media filenames`) and pushed to origin/master; exact SHA verification pending. Validation: lint PASS, typecheck PASS, Vitest 10 files/42 tests PASS, production build PASS, requirements suite 11/11 PASS, focused PostgreSQL integration 1/1 PASS, focused desktop/mobile Playwright assertions 2/2 PASS (runner required interruption after tests because managed web-server shutdown stalled). `git diff --check` PASS. Broad database suite was attempted without Docker permission and all 60 setup cases failed to connect; the focused DB test was then rerun with authorized Docker access and passed. No live credentials or .local data staged.

Exact remote verification succeeded: origin/master resolved to 029f21ebe723272d474d09697fc7850c39ba3017.
<!-- SECTION:NOTES:END -->

