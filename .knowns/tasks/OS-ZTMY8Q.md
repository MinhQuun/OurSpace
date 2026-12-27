---
id: OS-ZTMY8Q
title: Stage10.10 — M07 Reports, export, audit và recovery
status: in-review
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:51:24.860Z'
updatedAt: '2026-12-26T20:30:56.390Z'
timeSpent: 0
---
# Stage10.10 — M07 Reports, export, audit và recovery

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-10 · AC-M07-41–44,76–85 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 ACL hai thời điểm, CSV và structured, thùng rác 30 ngày, phục hồi GS-01–12.
- [ ] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
10.05 · Báo cáo theo quyền, CSV và JSON kiểm quyền lúc tạo và giao, Trash/Restore không xóa gốc. Đối chiếu 12 GS sau reload và pg_dump/restore local trong DB synthetic. OS-QGNCJR rà soát sau tích hợp.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
10.05 · 0362. Quyền xuất gắn theo grant, kiểm lại lúc giao, CSV và JSON, hồi phục qua M10. PostgreSQL chọn lọc 28/28 (387,561 s), gồm test_m07_recovery_gs01..12, mỗi bộ pg_dump/pg_restore DB độc lập, đối chiếu toàn bộ bảng M07, tham chiếu, reload A/B và retry GS-10. Playwright 24/24 desktop/mobile, unit 400/400. Chờ review, bổ sung kiểm tra audit điều chỉnh REV-0081, Quality và OP-03.
<!-- SECTION:NOTES:END -->

