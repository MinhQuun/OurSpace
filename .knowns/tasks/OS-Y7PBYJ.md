---
id: OS-Y7PBYJ
title: Stage05.22 — M01 Advanced Editor lock and visibility states
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - advanced-editor
  - layers
  - lock
  - visibility
createdAt: '2026-12-06T08:06:27.375Z'
updatedAt: '2026-12-06T08:25:35.218Z'
completedAt: '2026-12-06T08:25:10.974Z'
timeSpent: 1139
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-18
---
# Stage05.22 — M01 Advanced Editor lock and visibility states

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the next Advanced Editor slice from Approved Master Spec §§6.4–6.5 and AC-18: persist per-element locked and hidden state for existing text/image layers. Keep hidden elements manageable in an accessible responsive layer list; locked elements cannot be moved, resized, rotated, or have their content edited until unlocked. Preserve stable element IDs, ordering and media identity. This does not claim Advanced Editor P0 complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner/editor can lock and unlock each existing text/image element in Draft; lock state survives reload and blocks element mutation until unlocked.
- [x] #2 Owner/editor can hide and show existing text/image elements in Draft; hidden elements are absent from canvas/render output but remain discoverable and manageable in an accessible layer list.
- [x] #3 Versioned authenticated commands recheck current Book/Page ACL and Draft status, fence Page version, support exact idempotent retries, and emit a single audit/outbox event; stale/revoked/Published writes do not persist.
- [x] #4 PostgreSQL integration and desktop/mobile browser tests verify persistence, hidden layer management, locked interaction denial, element/media identity preservation, current ACL, and retry behavior.
- [x] #5 Lint, typecheck, unit/DB/E2E tests, production build, focused report, small commits, and remote push are verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect the current Page Element JSON contract and Advanced Editor canvas/layer controls after re-reading M01 spec and review findings. 2. Add one versioned idempotent database/service/API command for lock/visibility flags while preserving all other JSON. 3. Add responsive accessible layer list and state controls; locked elements remain selectable for unlock, hidden elements remain manageable without canvas exposure. 4. Add service/HTTP and PostgreSQL tests for retries, stale/revoked/Published denial, state persistence and identity/media preservation; add desktop/mobile E2E. 5. Run lint/typecheck/full unit/requirements, focused DB/E2E, build, audit/diff scan; commit/push source and report separately; close task only after remote verification.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Completed and pushed source commit 557cfb1118f5cda4686b84720ba58e900ed88cdc and Build Report commit 48a7a7952cf3819e4823aaba7f425253b60fa578 to origin/master. Verification: lint; typecheck; Vitest 33 files/162 tests; requirements 18/18; production build 107 pages; focused PostgreSQL integration 1/1 including exact retry/conflict, locked mutation denial, stale-version and Published denial, hidden snapshot filtering; authenticated desktop/mobile E2E 2/2 including state persistence/reload, hidden layer management, disabled locked controls, and media usage preservation. `git diff --check`, staged heuristic secret scan, and exact remote SHA checks passed. Synthetic data and isolated local test services only; no production/real credentials. This task completes its Stage05.22 slice only; Stage05 and the full Goal continue.
<!-- SECTION:NOTES:END -->

