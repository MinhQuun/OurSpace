---
id: OS-JJ5NRF
title: Stage08.02 — M04 Itinerary Timeline/Planning, Unscheduled, TZ/DST, Place Picker and Directions
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:41.303Z'
updatedAt: '2026-12-25T15:14:14.704Z'
completedAt: '2026-12-25T15:14:14.704Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-11,AC-M04-12,AC-M04-13,AC-M04-14,AC-M04-15,AC-M04-16,AC-M04-17,AC-M04-18,AC-M04-19,AC-M04-20,AC-M04-48,AC-M04-49
---
# Stage08.02 — M04 Itinerary Timeline/Planning, Unscheduled, TZ/DST, Place Picker and Directions

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-02. D05-D07,D09-D10. AC-M04-11..20,48..49. TP-05..08,15.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Timeline and Planning views share Activity model with Unscheduled, untimed, overnight, timezone/DST validation, overlap warnings, move/reorder preserving ID/notes/links.
- [x] #2 Reuse M03 Place Picker ID without duplicating places, handle removed/private Place safely, update add_place_stop compatibly, and open external directions without fake coords/ETA.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
08.02 · D05–07,09,10,18,21. Kiểm tra migration 0342 và hợp đồng M03/M05. Sửa ACL Place, thứ tự và xung đột khi lưu, xác minh PostgreSQL và Playwright hai phiên desktop/mobile (AC 11–20,23–24,48–49,58,61,67).
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
08.02 · Migration 0342, /api/trips, itinerary/. travel_planner_itinerary.py kiểm tra M03 trip.add, ACL nguồn bị mất, qua đêm, trùng giờ, move, reorder, ID và notes. itinerary-collaboration.spec.ts kiểm tra chọn Place, directions, DST gap/fold và Timeline. PostgreSQL chọn lọc 5/5 và bổ sung 2/2 (1 ca chạy lại), desktop/mobile M04 6/6 và M03 2/2. Tự rà soát. Review độc lập và Quality cuối thuộc OS-PNGPKG.
<!-- SECTION:NOTES:END -->

