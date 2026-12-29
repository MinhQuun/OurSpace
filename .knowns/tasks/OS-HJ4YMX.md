---
id: OS-HJ4YMX
title: Stage13.05 — M10 Pairing và dữ liệu cá nhân trước ghép
status: in-progress
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:30:11.765Z'
updatedAt: '2026-12-29T07:08:38.986Z'
timeSpent: 0
---
# Stage13.05 — M10 Pairing và dữ liệu cá nhân trước ghép

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-01 / D01–06 / AC01–12 / QA01–03. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Danh tính xác minh, hai consent, một Space Active, lời mời 48h
- [ ] #2 Retry sau mất ACK, revoke race, expired/replay, dữ liệu cũ Private
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Danh tính xác minh, hai consent, một Space Active, lời mời 48h. Retry sau mất ACK, revoke race, expired/replay, dữ liệu cũ Private. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

