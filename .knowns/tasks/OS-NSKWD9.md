---
id: OS-NSKWD9
title: M02 — Repair Playwright media webServer shutdown hang
status: done
priority: high
labels:
  - m02
  - playwright
  - test-infra
createdAt: '2026-12-02T07:37:17.584Z'
updatedAt: '2026-12-03T05:16:46.647Z'
completedAt: '2026-12-03T05:16:46.647Z'
timeSpent: 0
spec: Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md
---
# M02 — Repair Playwright media webServer shutdown hang

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Investigate Playwright media E2E runner hanging after all assertions pass. DEBUG=pw:webserver proved teardown stops at `Terminating the WebServer`; current config uses webServer command, which spawns through shell on Windows and waits for forced process-tree termination. Replace runner lifecycle with a direct child process lifecycle and verify clean exit for desktop/mobile specs.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Media Playwright configuration starts/stops Next without shell-based webServer teardown hanging.
- [x] #2 The focused desktop media-export UI run exits with code 0 and prints a test summary.
- [x] #3 The desktop and mobile media-export UI specs pass and the runner exits cleanly.
- [x] #4 Lint, typecheck, and relevant existing tests pass; no reviewer-owned files or unrelated Known task files are committed.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Focused media export E2E reproduced the issue: DEBUG=pw:webserver showed teardown stuck after `Terminating the WebServer` on Windows due shell-spawned webServer process lifecycle. Replaced it with Playwright globalSetup that launches Next directly with child_process.spawn and waits for a loopback health endpoint; teardown now terminates/waits for that exact child with bounded escalation. One-test check passed/exited 0; full desktop/mobile export UI passed 4/4 and exited 0. npm test 25 files/95 tests; requirements 17/17; typecheck, lint, build, diff --check passed. Need commit/push verification still pending.

Final checks completed: lint and typecheck passed after removing the stale import; production build passed and emitted the full route table; full Vitest 25/95, requirements 17/17, and four desktop/mobile media E2E cases passed. `git diff --check` passed. All changed application source is the two Playwright harness files; credentials are loaded only from ignored local `.local` files and a random per-run recovery key; no secret value is committed.

2026-12-03 independent continuation evidence: fresh randomized DB tests for full-library pagination, variant/artifact ACL/expiry, and bounded cleanup passed 3/3; desktop/mobile media export UI passed 4/4 at 390px/1280px; live PostgreSQL + private Storage + worker + authenticated HTTP artifact suite passed 3/3; private Storage integration passed 6/6; targeted cleanup runner tests passed 4/4. Current master Quality gates run also passed lint/typecheck/unit/requirements/history audit/npm audit/build/general E2E/full DB suite/DB runtime/Storage/database/auth-environment/auth tests and was executing the final auth HTTP suite at the time of this note. These are implementation/evidence task completions only; reviewer-owned Docs/04 statuses remain unchanged and must not be claimed closed.
<!-- SECTION:NOTES:END -->

