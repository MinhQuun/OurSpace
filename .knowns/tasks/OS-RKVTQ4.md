---
id: OS-RKVTQ4
title: Stage10.04 — M07 Settlement từng phần và net balance
status: in-review
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:02.983Z'
updatedAt: '2026-12-26T16:37:31.213Z'
timeSpent: 0
---
# Stage10.04 — M07 Settlement từng phần và net balance

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-04 · AC-M07-22–27,75 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Chỉ receiver xác nhận, chống lặp, tranh chấp, correction, đối soát theo currency và DEC-03.
- [ ] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
10.03 PASS local: 0360 (361 mig), GS-03/04, race double-confirm, reversal, DEC-03 30d legacy vs OP-03 fail-closed >30d, E2E desktop/mobile 2/2. Chờ review & CI.
<!-- SECTION:NOTES:END -->

