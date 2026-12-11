---
id: OS-6Q75SC
title: Stage05 — verify M01 AC-40 browser synchronization p95
status: todo
priority: high
labels:
  - stage05
  - m01
  - p0
  - acceptance
  - performance
  - desktop
  - mobile
createdAt: '2026-12-11T03:46:45.758Z'
updatedAt: '2026-12-11T03:46:45.758Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-40
---
# Stage05 — verify M01 AC-40 browser synchronization p95

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §8.11 and AC-40 require at least 95% of common changes to be visible to the authorized peer within two seconds on a defined stable QA environment. Current scripts/photobook_collaboration_probe.mjs records one concurrent propagation measurement, asserted by scripts/integration_db.py; that single sample does not establish a percentile across representative browser actions. Add explicit desktop/mobile browser timing evidence, preserve durable ACK and convergence checks, and document environment, sample count and calculated p95.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 A defined stable local QA setup records repeated common edits from an authenticated account to an authorized peer browser on desktop and mobile; upload and deliberate offline phases are excluded from this measurement only.
- [ ] #2 Report the raw sample count, elapsed peer-visible latency and p95, with at least 95% within two seconds and durable ACK/convergence also verified.
- [ ] #3 Keep the result distinct from independent reviewer/CI sign-off and include its exact committed source and environment in the Stage 05 evidence report.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect the existing two-session browser scenario and probe; add representative repeated common edits with peer-visible timing and canonical saved-state assertions; run against fresh synthetic DB at default request policies; record evidence and commit the isolated Stage05 slice.
<!-- SECTION:PLAN:END -->

