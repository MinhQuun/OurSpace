---
id: OS-TZXJPF
title: Stage10.08 — M07 Recurring candidates
status: done
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:18.802Z'
updatedAt: '2026-12-27T03:58:58.586Z'
completedAt: '2026-12-27T03:58:58.586Z'
timeSpent: 0
---
# Stage10.08 — M07 Recurring candidates

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-08 · AC-M07-66–69 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Kỳ theo múi giờ, sửa/dừng quy tắc, retry đồng thời không tạo paid.
- [x] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Verified at 43ef16ac0e81430a31058a00b500c807d744376c: M07 Independent Reviewer ACCEPT (0 CRITICAL/HIGH/P0-blocking MEDIUM) and Quality #792 PASS (https://github.com/MinhQuun/OurSpace/actions/runs/52050660507: postgres 22m 11s, application 20m 16s, verify 2s, total 22m 19s). 0361 recurring candidates, timezone/leap-year & concurrent idempotency verified.
<!-- SECTION:NOTES:END -->

