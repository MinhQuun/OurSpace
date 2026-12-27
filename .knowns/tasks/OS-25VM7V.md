---
id: OS-25VM7V
title: Stage11.01 — M08 Khoảnh khắc và bộ sưu tập
status: in-progress
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:47:53.748Z'
updatedAt: '2026-12-27T14:48:00.207Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.01 — M08 Khoảnh khắc và bộ sưu tập

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-01 · AC-M08-01–10,15,76,77 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Ngày xảy ra, Private, publish/archive, phân trang và xung đột sửa
- [x] #2 Góc nhìn từng tác giả, nhiều bộ sưu tập và lọc ACL trước đếm. QA 01–03,17
- [ ] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Ngày xảy ra, Private, publish/archive, phân trang và xung đột sửa. Góc nhìn từng tác giả, nhiều bộ sưu tập và lọc ACL trước đếm. QA 01–03,17. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Rà phạm vi ACL trong mốc 11.01 trước khi tích hợp. Phát hiện truy vấn count Collection bỏ qua quyền Moment và tạo Milestone có Anniversary ngầm chia sẻ. Kiểm thử hồi quy tài khoản A/B, chưa nghiệm thu các AC.

11.02 · SM-02–05,19. Timeline seek theo ngày và ID, bộ lọc, Gallery, chỉnh sửa và đổi quyền có phiên bản, góc nhìn, xóa Collection không xóa Moment. Test QA 01–03/17.

11.02 · A1 và A2 ở scripts/m08_workspace_integration.py (7/7 trên 0380) xác minh lọc Collection, hai tác giả, version conflict, nhiều membership và xóa Collection. stories.spec.ts trên desktop và mobile xác minh riêng tư, publish, 14 mục cùng ngày, mất phản hồi sau lưu và editor bị revoke (QA 01–03,17). Còn liên kết nguồn, UI và review. Xem ma trận M08 11.02.
<!-- SECTION:NOTES:END -->

