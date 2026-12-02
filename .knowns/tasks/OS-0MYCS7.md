---
id: OS-0MYCS7
title: M02 — Run the export poller as a supervised local Compose service (REV-0007)
status: done
priority: medium
labels:
  - stage04
  - m02
  - worker
  - runtime
  - review-rev-0007
  - p0
createdAt: '2026-12-02T06:01:15.316Z'
updatedAt: '2026-12-02T06:33:01.151Z'
completedAt: '2026-12-02T06:33:01.151Z'
timeSpent: 0
parent: OS-XH806W
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# M02 — Run the export poller as a supervised local Compose service (REV-0007)

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Close the checked-in runtime gap for M02 export processing without deploying production: add a restart-supervised local Compose worker service using the existing authenticated poller and documented local application origin. Keep the worker token external to Git and verify transient API failure retries plus service configuration.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Compose provides a local `media-export-worker` service supervised with `restart: unless-stopped`, configured only from local environment variables and not automatically deploying or exposing secrets.
- [x] #2 The poller supports the documented Windows Docker Desktop host-gateway URL while retaining HTTPS-only non-loopback origins and rejecting unsafe HTTP destinations.
- [x] #3 A regression proves the poller stays alive and retries after a temporary application HTTP error; the Compose configuration validates without revealing token values.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Inspect current worker poller, Compose conventions, env-example, and existing Python tests. 2. Add a narrowly scoped local Compose profile/service with restart supervision and document its origin/token settings. 3. Extend safe URL validation only for the exact local Docker Desktop gateway and add a retry regression for transient HTTP errors. 4. Validate Python, compose config, lint/typecheck/build and existing suites; verify no local token is tracked. 5. Commit/push only the task files, then update Build Report and push it separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implementation and local service verification complete. Commit 566149da91cd798ad91c65d3dba5ac1eb0716baa pushed to origin/master and exact SHA verified. Added restart-supervised Compose profile using an external token and pinned Python image; the poller now permits only HTTPS or the specific local Docker Desktop host gateway for HTTP and retries temporary HTTP errors. Fixed Next's empty Request stream being misclassified as a payload; added empty-stream/payload regression tests and a real worker-runtime empty-queue integration case. Validation: lint, typecheck, build, Vitest 25 files/95 tests, requirements 17/17, focused live worker runtime/artifact test 2/2, poller unit 2/2, Compose config services pass. Local container ran idle successfully, stayed running through app outage with retry logs, then resumed 200 polls after app restart (restart count 0); container/server stopped after test. Git diff check passed. npm audit network request failed in this run; previous code snapshot had production audit 0 vulnerabilities. No production service or secret used. Stage04 and parent export acceptance remain open.
<!-- SECTION:NOTES:END -->

