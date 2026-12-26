---
id: OS-TZXJPF
title: Stage10.08 — M07 Recurring candidates
status: in-review
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:18.802Z'
updatedAt: '2026-12-26T20:13:33.486Z'
timeSpent: 0
---
# Stage10.08 — M07 Recurring candidates

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-08 · AC-M07-66–69 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Kỳ theo múi giờ, sửa/dừng quy tắc, retry đồng thời không tạo paid.
- [ ] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
10.04 · 0361 · Chu kỳ gắn mốc thời gian, kỳ dự kiến có snapshot, chặn trùng khi chạy đồng thời và thử lại, tạm dừng và kết thúc. PostgreSQL 3/3 (39,379 s). Playwright M07 cùng M06 recovery và M03 trip-expense 20/20 (54,8 s) trên ourspace_m07_1004e. Chờ review độc lập và Quality, chưa đóng AC.
<!-- SECTION:NOTES:END -->

