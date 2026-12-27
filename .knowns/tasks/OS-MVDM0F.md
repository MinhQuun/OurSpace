---
id: OS-MVDM0F
title: Stage11.05 — M08 Capsule Builder, snapshot và Seal
status: in-progress
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:17.347Z'
updatedAt: '2026-12-27T14:35:03.555Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.05 — M08 Capsule Builder, snapshot và Seal

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-05 · AC-M08-46–51,56–59 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Text, ảnh, video, reference, quyền M02, timezone/DST, preflight. QA 09–10
- [ ] #2 Seal nguyên tử, chữ ký đúng phiên bản, tranh chấp sửa và retry. QA 12
- [ ] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Text, ảnh, video, reference, quyền M02, timezone/DST, preflight. QA 09–10. Seal nguyên tử, chữ ký đúng phiên bản, tranh chấp sửa và retry. QA 12. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.01 · Giao nhận và quyền. Kiểm tra bản làm việc có sẵn với D35/DEC-02, giữ nguyên lifecycle M10, dùng Space mới có đủ consent và yêu cầu xác nhận theo từng nội dung.

11.01 · 0376 m08_seal_verified và snapshot.spec.ts PASS desktop/mobile với ảnh M02 synthetic, kiểm phiên bản sau khi sửa. Còn DST, video, tải lỗi, thiếu dữ liệu, race sửa và Seal. Chi tiết trong Docs/BuildReports/Stage-11-Special-Moments.md. Chờ review độc lập.
<!-- SECTION:NOTES:END -->

