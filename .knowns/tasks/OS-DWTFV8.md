---
id: OS-DWTFV8
title: Stage05.8.1 — M01 add and duplicate Pages
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - page-manager
  - idempotency
createdAt: '2026-12-03T10:08:27.391Z'
updatedAt: '2026-12-03T14:15:28.560Z'
completedAt: '2026-12-03T14:15:28.560Z'
timeSpent: 0
parent: OS-E6ZKM1
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D08
  - AC-38
  - AC-42
---
# Stage05.8.1 — M01 add and duplicate Pages

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the first isolated Page Manager structure task: add a blank Page or duplicate an authorized source Page into a fresh stable Page. Owner and active Editor can use controls only within the current Book/Page ACL. Operations must be idempotent, concurrency-safe, preserve inherited access, assign fresh IDs to the duplicate Page and copied elements, never copy grants, and leave existing Page IDs/order intact.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authenticated same-origin rate-limited API and owner/editor responsive controls display persisted Pages, with desktop/mobile E2E and fresh PostgreSQL integration passing.
- [x] #2 Owner or an active Editor with a current Book grant can add a blank Page; duplicate is allowed only when the actor can currently read the source Page. Viewer/Commenter/ungranted actors cannot mutate structure.
- [x] #3 A concurrent or retried identical command converges to one result, while independent concurrent add commands both succeed with distinct stable IDs and a valid order; duplicate rejects a stale source Page version and mismatched command replay without altering existing Pages.
- [x] #4 Duplicate creates one Page with a fresh stable ID and fresh IDs for copied elements, preserves supported content, layout and orientation, preserves a source Page private override instead of widening access, never copies grants, and does not bypass current media authorization.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect the approved PB-05/AC-38/AC-42 contracts and existing session, resource grant, idempotency and revision patterns. 2. Add a new migration with atomic actor-scoped add/duplicate commands, concurrency fencing, audit/outbox, and no direct table grants. 3. Add strict service/HTTP validation and accessible mobile-friendly add/duplicate controls using real API responses. 4. Add unit, fresh PostgreSQL, and desktop/mobile E2E coverage for ACL, retry, stable Page/element IDs, inherited access and no copied grants. 5. Run required quality gates, audit the staged diff/secrets, commit and push one task-sized change, verify CI/remote, update Build Report and reread the full Findings file.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation pushed in commit 9375578 (origin/master). Passed lint, typecheck, 27 Vitest files / 113 tests, requirements 17/17, Next build (41 pages), and Photobook desktop/mobile E2E 2/2. Fresh randomized PostgreSQL integration is still unverified locally: Docker Engine denied access on Windows; CI is expected to run it. Keep task in-progress pending PostgreSQL evidence.

Fresh randomized PostgreSQL integration passed locally 1/1 after running the authorized disposable Docker test with elevated local access. GitHub Quality gates run 47122082368 for commit 93755782b54dcf838da9e224f153046e7412e27f completed success, including lint, typecheck, unit/requirements, full-history repository audit, npm audit, build, database migration/integration, Photobook desktop/mobile E2E, auth, and runtime/storage steps.
<!-- SECTION:NOTES:END -->

