---
id: OS-CTCTJ8
title: Stage05.60 — implement browser element lease client
status: in-review
priority: high
labels:
  - stage05
  - m01
  - p0
  - realtime
  - object-lease
  - browser
createdAt: '2026-12-09T03:30:11.956Z'
updatedAt: '2026-12-09T03:34:57.945Z'
timeSpent: 202
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.2
  - M01 §8.3
  - M01 §8.4
---
# Stage05.60 — implement browser element lease client

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the real browser lease protocol for one Photobook Page element: generate a canonical 256-bit per-instance token in memory, acquire, renew, and release through the authenticated element lease route; classify busy and lost lease without leaking holder identity. This prepares pointer integration and SQL layout-write fencing, and does not claim M01 P0 complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Each browser instance generates a canonical 43-character 256-bit base64url token with cryptographic randomness, keeps it only in memory, and targets one encoded Book/Page/element lease URL.
- [x] #2 Acquire distinguishes granted, busy (409), and denied/invalid responses without exposing another holder; renew reports lost ownership and release is safe to call after failed or repeated acquisition.
- [x] #3 Protocol requests use same-origin credentials and JSON with only leaseToken; tests verify method/body/path, token shape/uniqueness, busy/denied/release, and no storage or accidental token logging.
- [x] #4 Lint, typecheck, relevant tests and production build pass; focused diff/secret scan is clean; commit and push use Goal's Conventional Commit, Stage and Related fields with verified remote SHA.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Read approved M01 realtime requirements and Next 16 client-component guide; add a focused browser lease transport beside the Advanced Editor, with a minimal injectable fetch boundary for meaningful unit tests. Validate, inspect Git diff/secrets, commit/push this independent protocol slice, update Build Report, then continue pointer lifecycle and database write fencing.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented real same-origin JSON lease transport with 256-bit canonical random token held only in memory. Distinguishes granted/busy/denied, tracks held token for later fenced layout writes, renews, releases once, and deletes a late successful acquisition after cancellation. Focused Vitest 4/4, targeted ESLint, typecheck and production build (108 routes) passed. This client is not yet wired to pointer drag; SQL layout-write fencing and two-session E2E remain subsequent slices. Commit/push evidence to follow.

Source/task commit be0f6802e930f0cf0c7d0528bc0fd91ef26ce216 (`feat(m01): add browser element lease client`) pushed to origin/master; git ls-remote matched exact SHA. Build Report Stage 05.60 records focused tests 4/4, lint/typecheck/build 108 routes and the remaining pointer/SQL fencing work. Quality Gates automatic push trigger is paused by pre-existing user commit a06ea53, so no CI success is claimed.
<!-- SECTION:NOTES:END -->

