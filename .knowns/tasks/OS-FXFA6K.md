---
id: OS-FXFA6K
title: Stage05.38 — M01 Photobook archive, trash and restore lifecycle API
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - book-lifecycle
  - archive
  - trash
  - restore
  - database
  - api
createdAt: '2026-12-08T05:15:31.832Z'
updatedAt: '2026-12-08T05:56:08.133Z'
completedAt: '2026-12-08T05:56:08.133Z'
timeSpent: 0
spec: Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md
fulfills:
  - P0-M01-10
---
# Stage05.38 — M01 Photobook archive, trash and restore lifecycle API

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the approved M01 Book lifecycle that is currently represented by status labels but has no archive/trash commands. Owner-authorized archive and restore, explicit soft-trash and restore within the minimum 30-day retention, immutable Published/revision history preservation, and no cascade deletion of Page, Diary Snapshot, or M02 asset references. Persist transitions atomically with audit/outbox/idempotency and current ACL/version checks; add database and authenticated API regression tests. Keep the UI as a separate next slice.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The Book Owner can archive an active Draft or Published Book and restore it; restoring chooses Published when an immutable publication exists, otherwise Draft, without changing publication history.
- [x] #2 The Book Owner can explicitly move an active or archived Book to M10 Trash; the source and Trash record transition atomically, with an expiry no earlier than 30 days.
- [x] #3 Only the current Owner may archive, restore from archive, or trash the Book; only the current Owner may restore a trashed Book before expiry. Unauthorized, stale-version, invalid-state and altered-command retries do not mutate state.
- [x] #4 Transitions use expected Book versions, exact idempotent command receipts, audit and outbox records. Archive/trash/restore preserve Pages, immutable Published content, Diary snapshots, M02 usage references and source media.
- [x] #5 Focused PostgreSQL and authenticated API tests cover allowed transitions, unauthorized actors, version conflict, exact/altered retry, Trash expiry and preserved references.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Trace the approved M01 Book lifecycle rules, M10 Trash contracts, existing Book status/version/authorization model, and local Next.js route guidance.
2. Define precise acceptance criteria and implement transactional DB commands for Owner-only archive, archive restore, soft-trash and pre-expiry restore with idempotent receipts, audit/outbox, and safe preservation of references.
3. Add authenticated routes/service boundaries and focused database/API tests for allowed transitions, wrong actor, stale version, altered retry, expiry and no-cascade behavior.
4. Run lint, typecheck, focused tests and relevant integration checks; inspect diff and changed-file secrets; update report; commit/push the completed slice.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented M01 archive/archive-restore, atomic Book+M10 Trash, and pre-expiry restore transition through the existing M10 restore endpoint. Added migration, service/API boundary, route, HTTP authorization tests, and a PostgreSQL integration scenario with published and draft restore, archived-to-trash, wrong actor, stale version, altered idempotency retries, 30-day expiry, and assertions that Pages, immutable publication, Diary snapshot provenance, M02 usage links, and source media survive. Verified: lint, typecheck, Vitest 39 files/200 tests, requirements 18/18, Next build 108 routes, full DB suite 92/92 (including realtime POC), focused DB scenario after final assertions 1/1, and HTTP boundary 27/27. Follow-up gaps are deliberately separate: no photobook lifecycle UI yet; M10 permanent purge currently rejects M01 items pending safe domain cleanup implementation.
<!-- SECTION:NOTES:END -->

