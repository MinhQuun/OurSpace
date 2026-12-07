---
id: OS-VBVY63
title: Stage05.27 — Persist freeform text layer edits
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - advanced-editor
  - text-editing
  - mobile
  - e2e
  - database
createdAt: '2026-12-07T07:38:36.520Z'
updatedAt: '2026-12-07T07:59:26.933Z'
completedAt: '2026-12-07T07:51:11.545Z'
timeSpent: 744
parent: OS-P6KX1A
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-19
  - AC-25
  - AC-38
  - D06
  - D07
  - D15
---
# Stage05.27 — Persist freeform text layer edits

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Allow an authorized Owner/Editor to select a canvas text layer and edit its content from the Advanced Editor. Persist through a page-version-fenced PostgreSQL command and authenticated API. Preserve stable element identity, layout, role, text semantics, other elements, and M02 usage links. Exact retries must be idempotent; altered reuse, stale version, revoked/private Page access, locked elements, and Published Books must not mutate content. Add accessible responsive editing, conflict feedback/retry, and real PostgreSQL plus desktop/mobile tests with synthetic data.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An Owner or authorized Editor can select an existing canvas text layer and persist changed text; the stable element ID, layout, rotation, visibility, lock state, role, and all other Page elements remain unchanged.
- [x] #2 The PostgreSQL command validates current Book/Page authorization, Draft status, Editor access to private Pages, unlocked text target, expected Page version, strict request shape, and exact idempotency; stale, revoked, locked, Published, unauthorized, or altered retries cannot mutate the Page.
- [x] #3 An exact retry reuses one command receipt, audit event, and outbox event; successful mutation increments Page/Book/resource versions and changes only the target element's text.
- [x] #4 The responsive Advanced Editor exposes an accessible text editor for a selected text layer, shows truthful saved/conflict/error states, retains the exact request for safe retry, and renders the persisted text after reload and in the Published Reader/PDF snapshot pipeline.
- [x] #5 Focused PostgreSQL integration, authenticated desktop/mobile E2E, lint, typecheck, related tests, requirements suite, and production build pass with synthetic test data.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Reconcile the latest Findings document and Stage05 Advanced Editor scope; inspect existing canvas selection/state, M01 command patterns, PDF/Reader projection, and Next.js guides.
2. Add an additive security-definer PostgreSQL command that locks/rechecks Book/Page access, Draft state, unlocked text target and version; exact retries are idempotent and preserve all unrelated JSON/media references while recording receipt/audit/outbox.
3. Wire strict service validation and an authenticated/rate-limited API; expose accessible text editing for a selected text layer with retry and conflict behavior on desktop and mobile.
4. Add unit, HTTP boundary, focused PostgreSQL, and authenticated desktop/mobile E2E coverage for content-only mutation, ACL/version/lock denial, idempotency, reload, and snapshot output.
5. Run lint, typecheck, all relevant tests, requirements, production build, diff/secret review; commit/push source and Build Report separately, verify remote SHA, then close Known task.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Source commit ff561f0c4aa20ee8f1ceb647caecbc56bbbf8787 pushed to origin/master; Build Report commit 04e578a6ed8c92ebc5b86df367f69519b41ba8eb pushed and remote SHA verified. Lint/typecheck passed, Vitest 36 files/178 tests, requirements 18/18, build 108 routes, focused PostgreSQL integration 1/1, Photobook desktop/mobile E2E 6 passed/2 conditional probes skipped, diff and secret scan passed. Synthetic isolated test data only.



Follow-up verification: ACL regression commit d4ad50433bcfb70d6041514bedc6573fe89623f0 verifies a private Page grant permits edits/exact retry and revocation denies edits without text or version changes. Focused PostgreSQL integration coverage passed 2/2. Build Report commit 0ca463e9994e154cc46e2909527d69522185b9b8 was pushed and remote master SHA was verified.
<!-- SECTION:NOTES:END -->

