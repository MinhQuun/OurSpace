---
id: OS-PMFGKG
title: Stage10.06 — M07 Budget và cảnh báo
status: in-review
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:11.945Z'
updatedAt: '2026-12-27T03:18:23.942Z'
timeSpent: 0
---
# Stage10.06 — M07 Budget và cảnh báo

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-06 · AC-M07-31–42 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Bốn phạm vi, actual theo net duy nhất, planned riêng, ngưỡng và khóa kỳ.
- [ ] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
10.08: 0365 enforces shared_space scope on shared budgets (BR-M07-39) and rechecks pendingIds ACL on closedSnapshot. UI adds status filter, M10 permission link, confirmed list, archive button. PG 5/5 (66.322s), E2E desktop/mobile 18/18 (54.1s). Pending independent review & final Quality CI.
<!-- SECTION:NOTES:END -->

