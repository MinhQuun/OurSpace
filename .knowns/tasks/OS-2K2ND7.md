---
id: OS-2K2ND7
title: Stage10.09 — M07 Currency và FX snapshots
status: in-review
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:22.378Z'
updatedAt: '2026-12-26T20:13:45.893Z'
timeSpent: 0
---
# Stage10.09 — M07 Currency và FX snapshots

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-09 · AC-M07-04,43,61–65 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Không cộng chéo, tỷ giá thủ công, hai bên đồng thuận, OP-04.
- [ ] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
10.04 · 0361 · GS-08, FX tính chính xác, lưu nguồn và ngày. Đối soát JPY/VND có xác nhận hai bên. OP-04 còn chặn quy ước làm tròn và độ chính xác chính thức. PostgreSQL 3/3 (39,379 s). Playwright M07 cùng M06 recovery và M03 trip-expense 20/20 (54,8 s) trên ourspace_m07_1004e. Chờ review độc lập và Quality, chưa đóng AC.
<!-- SECTION:NOTES:END -->

