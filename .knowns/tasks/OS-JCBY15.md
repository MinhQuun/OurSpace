---
id: OS-JCBY15
title: Stage06.8.1 — Persist M05 Anniversary source dates and counting rules
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
  - anniversary
  - database
  - authorization
createdAt: '2026-12-21T03:26:53.918Z'
updatedAt: '2026-12-24T08:56:28.315Z'
completedAt: '2026-12-24T08:56:28.315Z'
timeSpent: 2545
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D08
  - AC-M05-16
  - AC-M05-17
  - P0-M05-03
---
# Stage06.8.1 — Persist M05 Anniversary source dates and counting rules

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the canonical M05 Anniversary aggregate and authenticated owner-scoped create/read operations. Preserve original calendar date, reference timezone, optional yearly recurrence, Feb 29 policy (Feb 28 default or Mar 1), and elapsed/ordinal counter mode. Never invent an original date or shift date-only values through UTC. Include DB migration and fresh PostgreSQL service/API tests; this task is persistence only, before UI and occurrence integration.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Anniversary is stored as its own M05 source record with an immutable-by-default original date and no generated fake source date.
- [x] #2 Owner-scoped authenticated reads and create operations enforce M10 resource ACL and keep private Anniversary fields out of unrelated sessions.
- [x] #3 Canonical records persist optional yearly recurrence, Feb 29 policy choice and elapsed/ordinal counter mode without modifying or synthesizing the original date.
- [x] #4 Reference IANA timezone is validated and date-only source/counter values are stored and returned without UTC date shifting; SQL clamps elapsed days to zero for future dates.
- [x] #5 Fresh PostgreSQL migration/integration plus authenticated service/HTTP tests prove private ACL denial, leap-date source preservation, counter stability, invalid values and same-command replay/conflict; all targeted and full regression gates pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Confirm M05 CC-09 and D08 rules plus review findings. 2. Inspect current module, migration, test and provisioning conventions. 3. Add additive schema and SECURITY DEFINER create/read operations, with owner/resource ACL and audit/outbox as required. 4. Add focused service/API and fresh PostgreSQL tests. 5. Run lint, typecheck and relevant test suites; review diff and secret exposure. 6. Commit using exact Stage/Related body, push origin/master and verify remote SHA; record results in Build Report.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage06.8.1 completed on 2026-12-21. Added additive migration 0287 with canonical M05 Anniversary source date, owner-bound M10 resource identity, RLS, SECURITY DEFINER register/list operations, idempotent command receipt, audit/outbox, reference-timezone date-only counter, Feb 29/counter policy storage and runtime grants. Added authenticated /api/calendar/anniversaries GET/POST and service/HTTP validation. Verification: focused service+HTTP Vitest 2 files/17 tests; full Vitest 52 files/298 tests; requirements 18/18; lint; typecheck; build 114 routes; focused fresh PostgreSQL test 1/1; full PostgreSQL suite 119/119 with M01 WebSocket and realtime probes passed. `git diff --check` clean. Independent Known worker was unavailable; local ACL/migration review and full DB verification completed, second-party review remains outstanding if required before Stage 06 closure. Anniversary UI/occurrence semantics are tracked by OS-JZDZSY.

06.40 review by capsule_review on ad027f76: AC3–4 verified in 0287 and service. Reopened AC5 for replay/version, live editor authorization and invalid timezone response. Recheck after fixes and full regression.

AC5 verified after REV-0054 independent recheck by capsule_review. Exact source bb6bb4c4189a7d5b310a0ec3b0f4db0601709183, Quality #776 https://github.com/MinhQuun/OurSpace/actions/runs/51544865055 completed successfully, 40/40 including Complete job. test_m05_anniversary_source_date_acl_and_date_only_counter covers leap date, invalid inputs, future clamp, ACL and revoked replay, disconnect/freeze and concurrent session revocation. Service/HTTP 42/42. Full local unit 356/356, requirements 18/18, PostgreSQL M05 21/21, full PostgreSQL 138/138, authenticated desktop/mobile 44/44 including linked reveal. CI confirmed 138 PostgreSQL tests, isolated M05 recovery and 42 Calendar cases.
<!-- SECTION:NOTES:END -->

