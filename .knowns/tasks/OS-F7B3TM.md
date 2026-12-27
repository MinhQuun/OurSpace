---
id: OS-F7B3TM
title: Stage11.02 — M08 Cột mốc và liên kết nguồn
status: in-progress
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:03.464Z'
updatedAt: '2026-12-27T10:07:35.728Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.02 — M08 Cột mốc và liên kết nguồn

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-02 · AC-M08-11–14,66–71,75 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 M05 là nguồn ngày duy nhất, đổi ngày, mất quyền, gỡ liên kết và giữ nguyên Seal. QA 18
- [ ] #2 ID và ACL M01–M07, không sao chép, tạo tự động hay xóa dây chuyền
- [ ] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. M05 là nguồn ngày duy nhất, đổi ngày, mất quyền, gỡ liên kết và giữ nguyên Seal. QA 18. ID và ACL M01–M07, không sao chép, tạo tự động hay xóa dây chuyền. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Rà phạm vi ACL trong mốc 11.01 trước khi tích hợp. Phát hiện truy vấn count Collection bỏ qua quyền Moment và tạo Milestone có Anniversary ngầm chia sẻ. Kiểm thử hồi quy tài khoản A/B, chưa nghiệm thu các AC.
<!-- SECTION:NOTES:END -->

