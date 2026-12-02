---
id: OS-S7YK86
title: M02 — Reflect expired export artifacts in job status (REV-0014)
status: done
priority: high
labels:
  - stage04
  - m02
  - export
  - p0
  - review-rev-0014
  - authorization
createdAt: '2026-12-02T03:39:14.631Z'
updatedAt: '2026-12-02T03:49:32.553Z'
completedAt: '2026-12-02T03:49:32.553Z'
timeSpent: 0
parent: OS-XH806W
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D14
---
# M02 — Reflect expired export artifacts in job status (REV-0014)

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Expose expired M02 media export artifacts as an effective Expired job state in the actor-scoped progress list and UI; keep expired downloads denied and preserve completed artifacts until the separate cleanup task.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An authenticated export-list query returns effective status expired and expiry timestamp for a completed artifact whose expiry is in the past, without exposing another actor's jobs.
- [x] #2 Gallery and album export job UI label expired jobs and do not render a download link; current completed artifacts remain downloadable.
- [x] #3 Fresh PostgreSQL integration verifies expired status, active artifact status, actor scoping, and no artifact byte release for expired artifacts.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Reconcile REV-0014 with approved M02 BRD 13.2 and current progress/artifact ACL query. 2. Add an additive migration exposing expiry and effective status in the actor-scoped progress projection while preserving runtime grants. 3. Update service/UI status handling and suppress downloads for expired jobs. 4. Add fresh PostgreSQL and relevant UI regressions, run lint/typecheck/unit/build/DB checks, inspect diff/secrets, update Build Report and push separate implementation/documentation commits. Do not edit reviewer-owned Docs/04 or claim Stage04/P0 complete.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented and pushed commit 7c90818b6054824bd5e941fb078cabb21a1c2d86 to origin/master. Migration 0170 exposes effective expired state and expires_at through actor-scoped progress; service/UI labels expired and suppresses downloads. Validation: lint, typecheck, build, 25 Vitest files / 91 tests, requirements 11/11, py_compile, diff check, fresh PostgreSQL integration 1/1 passed. E2E reported 4/4 desktop/mobile cases passed but hung during runner teardown; interrupted, so process exit was not clean. Local 0161 history checksum mismatch unchanged; 0170 applied locally for E2E without history alteration.
<!-- SECTION:NOTES:END -->

