---
id: OS-ZN61EV
title: Stage15.02 — Kiến trúc, chi phí và smoke hai tài khoản
status: in-progress
priority: high
labels:
  - stage15
  - handoff
createdAt: '2026-12-31T01:15:38.783Z'
updatedAt: '2026-12-31T01:39:36.707Z'
timeSpent: 0
---
# Stage15.02 — Kiến trúc, chi phí và smoke hai tài khoản

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Docs/00, Stage 15. Chỉ thao tác local, tách riêng quyền và chứng cứ tại đích. Xem Docs/BuildReports/Stage-15-Deployment-Handoff.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Kiểm kê runtime, cấu hình tách môi trường, giá và phê duyệt.
- [x] #2 Kiểm bản production local desktop/mobile A/B và deny, staging khi đủ quyền.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Kiểm kê runtime, cấu hình tách môi trường, giá và phê duyệt.
Kiểm bản production local desktop/mobile A/B và deny, staging khi đủ quyền.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
31/12/2026. Thử hai viewport Chromium và đối chiếu chi phí trong Docs/BuildReports/Stage-15-Final-Handoff.md. Chủ dự án chọn chuẩn bị Oracle Always Free. Đã kiểm manifest ARM64, profile worker đang ghim amd64. Không deploy, không push. Xem Stage-15-Oracle-Always-Free.md.

Smoke local 136 ca riêng đạt sau lượt kiểm tra bổ sung, Chromium desktop + Pixel 7 mô phỏng. Chưa deploy staging do không được duyệt. Hướng dẫn và gói chuẩn bị thử Oracle đã kiểm checksum local, không tự cấp tài nguyên. Giữ task in-progress chờ xác minh trên đích khi được phép.
<!-- SECTION:NOTES:END -->

