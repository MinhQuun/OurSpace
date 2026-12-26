---
id: OS-VKYNFP
title: Stage09.02 — M06 Vòng đời và bốn phương pháp đo Goal
status: done
priority: high
labels:
  - stage09
  - M06
  - p0
createdAt: '2026-12-26T08:21:32.631Z'
updatedAt: '2026-12-26T09:13:56.115Z'
completedAt: '2026-12-26T09:13:56.115Z'
timeSpent: 0
---
# Stage09.02 — M06 Vòng đời và bốn phương pháp đo Goal

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M06-03 · AC-M06-13–23,35–38,62,74–75. Docs/01 M06 §19.1, Docs/ReviewFindings/Stage-09-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Draft, validation Active, ngày lịch, Pause/Resume/Cancel, dashboard và lịch sử
- [x] #2 Numeric null/0 và vượt đích, Checklist, Outcome, Linked có trạng thái nguồn rõ ràng và xử lý mất mạng
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
09.02 · Giao dịch tạo Goal độc lập và liên kết Wish theo ACL. Draft, Active, Pause, Cancel, lịch sử thay đổi, tiến độ Numeric/Outcome và kiểm tra trạng thái nguồn. Tiếp tục với Task 09.03 và metric liên kết 09.04. Kiểm chứng qua PostgreSQL và E2E A/B.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
09.02: Draft/Active validation, definition version tăng khi đổi trường định nghĩa kể cả Draft, acceptChange ngoài Draft, rename/description không tăng, Pause/Resume/Cancel, Numeric/Outcome/Checklist/Linked UI và progress. test_m06_goal_lifecycle_and_progress + goals.spec.ts desktop/mobile 6/6; tích hợp Task/Milestone và linked M03 thực thuộc 09.03/09.04.
<!-- SECTION:NOTES:END -->

