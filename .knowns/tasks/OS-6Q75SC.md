---
id: OS-6Q75SC
title: Stage05 — verify M01 AC-40 browser synchronization p95
status: done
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
updatedAt: '2026-12-11T04:06:53.484Z'
completedAt: '2026-12-11T04:06:53.484Z'
timeSpent: 836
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
- [x] #1 A defined stable local QA setup records repeated common edits from an authenticated account to an authorized peer browser on desktop and mobile; upload and deliberate offline phases are excluded from this measurement only.
- [x] #2 Report the raw sample count, elapsed peer-visible latency and p95, with at least 95% within two seconds and durable ACK/convergence also verified.
- [x] #3 Keep the result distinct from independent reviewer/CI sign-off and include its exact committed source and environment in the Stage 05 evidence report.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect the existing two-session browser scenario and probe; add representative repeated common edits with peer-visible timing and canonical saved-state assertions; run against fresh synthetic DB at default request policies; record evidence and commit the isolated Stage05 slice.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Plan: measure 40 serialized common text/title changes, alternating owner/editor and field, before any deliberate network/ACK fault injection in the existing real two-session browser test. Record each peer-visible elapsed time, nearest-rank p95, and actual device viewports. Verify both durable saved indicators and canonical DB content after every sample, then restore original text/title so the existing conflict/revoke assertions keep their scope. Use fresh synthetic DB with default policies; local loopback QA, one worker, no throttling.

Focused authenticated two-session regression passed 2/2 on fresh ourspace_stage05_m01perf_20261211 with default policies. Each project measured 40 samples (10 Owner title, 10 Owner body, 10 Editor title, 10 Editor body); every sample's peer field, both Saved indicators and canonical DB value were checked. Desktop 1280x720, p95 232.80 ms; Pixel 7 emulation 412x839, p95 241.68 ms; both 40/40 <=2000 ms. Chromium 156.0.8078.4, Node 20.20.2, Windows 10.0.26300, loopback, one Playwright worker, no network throttling. Full 22-test M01 rerun on separately fresh default-policy DB is active; final source commit/raw timing artifact pending.

Final source verification passed: complete M01 authenticated E2E 22/22 on fresh default-policy ourspace_stage05_m01acceptance_20261211. Raw 40-sample/device evidence and normalized source hashes saved in Docs/BuildReports/Stage-05-AC40-Timings.json. Desktop p95 261.20 ms, mobile p95 234.32 ms; 40/40 on each device <=2000 ms. Both devices retained durable Saved/DB assertions plus subsequent conflict/retry/revoke coverage. Final lint/typecheck, unit 247/247, requirements 18/18, build 111 routes and randomized PostgreSQL integration 101/101 pass. Stage05.74 report distinguishes local/emulated/loopback results from independent review and CI. AC3 awaits exact scoped commit/push SHA in the report; no global sign-off is claimed.

AC3 verified: Stage05.74 report now names exact source/evidence commit ac007aba5463cbb5d1109b7e334212ffcdfcdb20, pushed fast-forward with matching origin/master SHA. Independently recomputed the timing artifact's normalized UTF-8/LF SHA-256 digests from git show at that commit for both M01 source/test files; both match. Report and raw artifact state the defined local/emulated-device timing scope and keep independent reviewer/CI sign-off separate. All three scoped AC are satisfied; task done. Stage05 remains in progress with 26 of the original review tasks still open and REV-0034/independent review/CI pending.
<!-- SECTION:NOTES:END -->

