---
id: OS-CCJYST
title: Stage08.04 — M04 M03 opt-in Visit link and M05 canonical Calendar two-way sync
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:46.004Z'
updatedAt: '2026-12-25T23:36:00.372Z'
completedAt: '2026-12-25T23:36:00.372Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-21,AC-M04-22,AC-M04-45,AC-M04-46,AC-M04-47
---
# Stage08.04 — M04 M03 opt-in Visit link and M05 canonical Calendar two-way sync

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-05. D17,D19. AC-M04-21..22,45..47. TP-14.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Completed Activity never auto-creates Visit; suggest existing M03 Visits to link or create new Visit with explicit confirmation and retry idempotency.
- [x] #2 Reuse M05 atomic Event create/link/sync/DEC-05 cancel choices; handle partial Trip reschedule sync failure, conflict, Pending/Failed and retry without duplicates.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
08.04b D08/17/19 AC21–22,45–47 và OS-VZGE7G AC2. Tái dùng save_visit và API M05, kiểm tra quyền song phương, phiên bản, chọn khi hủy, đồng bộ một phần, retry và không nhân bản. PG + Playwright hai thiết bị.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0345 + TP-14 Lịch chuyến đi và Lịch trình. PostgreSQL -k test_m04_sources 3/3 trong 40,736 s, gồm opt-in/reuse, quyền A/B, hủy 3 lựa chọn, xung đột, DST, lỗi ghi riêng 1 Event và retry. source-links.spec.ts 4/4 desktop/mobile 11,4 s gồm pull giờ M05, unlink, link Event có sẵn, đổi lịch có Booking, lỗi mạng và giữ ID. REV-0074 chờ review độc lập.
<!-- SECTION:NOTES:END -->

