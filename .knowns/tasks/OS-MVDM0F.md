---
id: OS-MVDM0F
title: Stage11.05 — M08 Capsule Builder, snapshot và Seal
status: done
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:17.347Z'
updatedAt: '2026-12-29T02:55:38.476Z'
completedAt: '2026-12-29T02:55:38.476Z'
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
- [x] #1 Text, ảnh, video, reference, quyền M02, timezone/DST, preflight. QA 09–10
- [x] #2 Seal nguyên tử, chữ ký đúng phiên bản, tranh chấp sửa và retry. QA 12
- [x] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Text, ảnh, video, reference, quyền M02, timezone/DST, preflight. QA 09–10. Seal nguyên tử, chữ ký đúng phiên bản, tranh chấp sửa và retry. QA 12. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.01 · Giao nhận và quyền. Kiểm tra bản làm việc có sẵn với D35/DEC-02, giữ nguyên lifecycle M10, dùng Space mới có đủ consent và yêu cầu xác nhận theo từng nội dung.

11.01 · 0376 m08_seal_verified và snapshot.spec.ts PASS desktop/mobile với ảnh M02 synthetic, kiểm phiên bản sau khi sửa. Còn DST, video, tải lỗi, thiếu dữ liệu, race sửa và Seal. Chi tiết trong Docs/BuildReports/Stage-11-Special-Moments.md. Chờ review độc lập.

11.07 · AC-46–59, QA-09,12,17,20. Cho lưu nháp thiếu giờ, hoàn chỉnh sau. Dùng expectedVersion và khóa khi thay đổi item/recipient/cộng tác viên, hiển thị nháp cho đúng cộng tác viên, xác nhận lại mỗi revision, cập nhật lựa chọn M02/M05, kiểm tra DST và retry Seal. Tiếp theo Unlock và cách phát thông báo.

11.07 · 0389–0391, CapsulesPanel, m08_change_capsule. C2 test_c_builder_revision_race_and_incomplete_seal PASS kiểm tra hai phiên sửa/Seal, v5→6 và lỗi thiếu dữ liệu. C3 snapshot.spec.ts và workspace.spec.ts PASS desktop/mobile (bộ M08 8/8, 52,5 s), video WebM thiếu rồi phục hồi, ảnh M02 do B thêm sau ký v5, xác nhận mới v6, chặn liên kết sai, DST và mất phản hồi sau Seal. Còn sắp xếp mục, xem trước, hành động đến hạn và review độc lập.

11.08 · UC-13–15, SM-14–15 et AC-57–59. Cho chọn bìa không chứa nội dung riêng và sắp xếp mục theo phiên bản. Tạo bước xem lại từ DB có kiểm tra quyền, giờ, tệp và người nhận trước khi ký, ràng buộc đúng phiên bản. Thử lại khi lỗi, thử thay đổi giữa xem lại và ký. Phối hợp OS-T77RKF để chỉ chiếu bìa đếm ngược khi được phép.

11.08 · 0392–0393, m08_capsule_layout và m08_review_capsule; kiểm tra trước khi ký, đổi bìa làm mất hiệu lực chữ ký, đổi thứ tự bảo toàn nội dung và SHA-256. C4 và hai ca c trước đó 3/3 PostgreSQL, M05 2/2. Tiếp tục kiểm tra tác vụ đúng hạn, review độc lập và recovery.

11.19 (33fbf17cf6dcf53887a021344e45337817500c94) · M08 Independent Reviewer = ACCEPT (0 CRITICAL/HIGH/MEDIUM, 7 LOW M08-LOW-01..07 khong chan P0). REV-0084..0090 = VERIFIED_FIXED. Quality #798 (52432153019, attempt 1, head_sha 33fbf17cf6dcf53887a021344e45337817500c94) PASS ca 3 job (postgres 29m 43s, application 20m 32s, verify 2s, tong 29m 51s).
<!-- SECTION:NOTES:END -->

