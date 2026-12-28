---
id: OS-T77RKF
title: Stage11.06 — M08 Mở Capsule và thông báo theo người nhận
status: in-progress
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:22.308Z'
updatedAt: '2026-12-28T06:40:06.413Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.06 — M08 Mở Capsule và thông báo theo người nhận

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-06 · AC-M08-52–55,60–65,73 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Mở rộng OS-BM1H60 cho A+B, clock server, ACL, Countdown, URL và tệp. QA 11,13
- [ ] #2 Job cũ, hủy, revoke, cạnh tranh mở và lỗi thông báo. QA 14, OP-02
- [ ] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Mở rộng OS-BM1H60 cho A+B, clock server, ACL, Countdown, URL và tệp. QA 11,13. Job cũ, hủy, revoke, cạnh tranh mở và lỗi thông báo. QA 14, OP-02. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.01 · Giao nhận và quyền. Kiểm tra bản làm việc có sẵn với D35/DEC-02, giữ nguyên lifecycle M10, dùng Space mới có đủ consent và yêu cầu xác nhận theo từng nội dung.

11.01 · 0373,0376,0378. test_c, snapshot.spec.ts và workspace.spec.ts xác minh quyền từng người và kiểm tra lại trước khi trả ảnh. Còn thông báo, Open khi mất file và race. Chi tiết trong Docs/BuildReports/Stage-11-Special-Moments.md. Chờ review độc lập.

11.07 · AC-46–59, QA-09,12,17,20. Cho lưu nháp thiếu giờ, hoàn chỉnh sau. Dùng expectedVersion và khóa khi thay đổi item/recipient/cộng tác viên, hiển thị nháp cho đúng cộng tác viên, xác nhận lại mỗi revision, cập nhật lựa chọn M02/M05, kiểm tra DST và retry Seal. Tiếp theo Unlock và cách phát thông báo.

11.07 · C3 kiểm tra từ chối cả ảnh và WebM trước giờ, sau mở nhận đúng byte WebM, kiểm tra lại quyền thu hồi ảnh. Không tính là xong đồng hồ/worker. Còn Countdown, hủy và cạnh tranh Open, thông báo in-app, kiểm tra thiếu file khi Open và review.

11.09 · D19–20, AC-50,60–64,73, SM-18. Lập lịch mở nguyên tử cho Capsule M05 và M08. Kiểm tra tại đúng hạn và trên từng thông báo M10, D35, tránh phát trùng sau lỗi, hủy, thu quyền, tác vụ cũ, phiên độc lập. Không cấp grant nội dung mới. Sau đó hoàn thiện Gallery, Countdown và Open.

11.09 · 0394–95, test_f_capsule_due_boundary_notices_and_races, test_z và workspace.spec.ts. Lỗi ghi lịch rollback Seal, lỗi ghi thông báo không làm mất quyền. Hai worker, Cancel/Open đúng hạn, Revoke/Open, thu hồi thông báo và số đếm, retry. M05/M10 3/3, M08 desktop/mobile 8/8. Chưa nghiệm thu độc lập, còn UI hủy, Countdown và kiểm tra mất tệp khi Open.
<!-- SECTION:NOTES:END -->

