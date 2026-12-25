---
id: OS-TCXDJ6
title: Stage08.03 — M04 Transport legs, multiple Stays and Bookings history
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:43.207Z'
updatedAt: '2026-12-25T15:25:03.366Z'
completedAt: '2026-12-25T15:25:03.366Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-25,AC-M04-26,AC-M04-27,AC-M04-28,AC-M04-29,AC-M04-30,AC-M04-31,AC-M04-34
---
# Stage08.03 — M04 Transport legs, multiple Stays and Bookings history

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-03. D11-D13. AC-M04-25..31,34. TP-09..11.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Multi-leg transport with distinct departure/arrival local timezones validated by true instant chronology, plus multiple stays with check-out >= check-in.
- [x] #2 Independent bookings reusable across participants/activities/legs/stays with lifecycle history, provider-recheck warning on Trip reschedule, and non-destructive cancel.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
08.03 · D08,D11–13. AC 25–34,60,70. Lưu nhiều chặng, nơi ở, đặt chỗ và liên kết bằng ID. Tách mã vé và tệp có ACL, kiểm tra quyền ở cả metadata, xem trước và tải trực tiếp. PostgreSQL, unit, browser A/B trên desktop và mobile.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
08.03 · 0343, logistics, travel_planner_services.py và logistics.spec.ts. PostgreSQL 2/2 và Travel desktop/mobile 8/8. Hai chặng, giờ Tokyo/LA, đổi timezone thiết bị, nhiều Stay, Booking gắn nhiều Activity, lịch sử hủy và recheck khi dời lịch.
<!-- SECTION:NOTES:END -->

