---
id: OS-KB62S7
title: Stage09.08 — M06 Giữ dữ liệu đủ 30 ngày ở cả hai đường xóa
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T15:05:40.394Z'
updatedAt: '2026-12-26T15:17:46.723Z'
completedAt: '2026-12-26T15:17:46.723Z'
timeSpent: 0
---
# Stage09.08 — M06 Giữ dữ liệu đủ 30 ngày ở cả hai đường xóa

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
D22, P0-M06-08, AC70–71, EX40–42. Tái hiện trên 0356, owner purge ngay làm mất item mặc dù expires_at còn 30 ngày.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Không thể purge trước hạn bằng M06 hoặc M10, restore giữ ID và không phục hồi quyền cũ
- [x] #2 Hết hạn cho phép purge, không xóa nguồn, kiểm tra UI hai thiết bị và backup
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Chặn ở trigger chung cho M06, trả trạng thái theo giờ DB, thử cả hai API và hai phía thời hạn.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0357 · AC1 test_m06_recovery_search_insights_export_and_restore từ chối purge M06/M10 trước hạn và phiếu đã restore, giữ ID và quyền riêng tư. AC2 sweep sau 31 ngày gỡ dữ liệu M06, nguồn còn nguyên, pg_dump/pg_restore so sánh hai tài khoản. S08 trên desktop/mobile kiểm tra nút xóa chưa có trước hạn. PG 13/13 và Playwright 46/46, không tính Savings.
<!-- SECTION:NOTES:END -->

