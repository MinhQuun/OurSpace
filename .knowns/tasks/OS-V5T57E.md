---
id: OS-V5T57E
title: Stage13.04 — M10 Đối soát M07 trong vòng đời Space
status: done
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:30:03.445Z'
updatedAt: '2026-12-29T07:08:38.649Z'
completedAt: '2026-12-29T07:08:38.649Z'
timeSpent: 0
---
# Stage13.04 — M10 Đối soát M07 trong vòng đời Space

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-09 / D34 / AC83 / QA27 / DEC-03–04. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Tách ledger và Settlement theo đúng Space khi Frozen và ghép lại
- [x] #2 Không tăng nghĩa vụ, không thay Partner xác nhận, test concurrency, OP-03/04
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Tách ledger và Settlement theo đúng Space khi Frozen và ghép lại. Không tăng nghĩa vụ, không thay Partner xác nhận, test concurrency, OP-03/04. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage 13.02 DONE: budget_savings.compute_balances_for_space, Space-bound settlement creation & reconciliation inside s.space_id, legacySpaceBalances in workspace view using clock_timestamp(), M07-NEW-05 lock order aligned with disconnect_space/finalize_expired_space, read_budget_savings_0363 revoked from ourspace_runtime. M10LifecycleTests 4/4 (46.697s), test_m07_outstanding_and_frozen_cutoff PASS. Stage13 Lifecycle Reviewer ACCEPT (REV-0104).
<!-- SECTION:NOTES:END -->

