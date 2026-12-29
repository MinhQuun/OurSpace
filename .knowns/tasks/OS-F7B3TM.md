---
id: OS-F7B3TM
title: Stage11.02 — M08 Cột mốc và liên kết nguồn
status: done
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:03.464Z'
updatedAt: '2026-12-29T02:55:37.665Z'
completedAt: '2026-12-29T02:55:37.665Z'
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
- [x] #1 M05 là nguồn ngày duy nhất, đổi ngày, mất quyền, gỡ liên kết và giữ nguyên Seal. QA 18
- [x] #2 ID và ACL M01–M07, không sao chép, tạo tự động hay xóa dây chuyền
- [x] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. M05 là nguồn ngày duy nhất, đổi ngày, mất quyền, gỡ liên kết và giữ nguyên Seal. QA 18. ID và ACL M01–M07, không sao chép, tạo tự động hay xóa dây chuyền. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Rà phạm vi ACL trong mốc 11.01 trước khi tích hợp. Phát hiện truy vấn count Collection bỏ qua quyền Moment và tạo Milestone có Anniversary ngầm chia sẻ. Kiểm thử hồi quy tài khoản A/B, chưa nghiệm thu các AC.

11.02 · SM-06–07. Liên kết, bỏ liên kết và đổi ngày qua M05 thật, test QA 18 với Capsule đã seal. M01–M07 còn lại cho 11.03.

11.02 · QA 18 · test_a_timeline_editor_scope_and_calendar_date so sánh hash, unlock_at, original_unlock_at trước và sau đổi ngày qua M05. test_a_moments_perspectives_collections_milestones che ngày/ID nguồn sau revoke. stories.spec.ts xác minh đổi ngày và unlink trên desktop/mobile. Còn liên kết nguồn, UI và review. Xem ma trận M08 11.02.

11.03 · AC-M08-11–13, 35–40, 68–71,75. Link Moment/Milestone và nguồn riêng cho Surprise theo ID. Tái kiểm tra quyền tại lúc chọn, đọc và mở file. Thử 2 phiên, ACL bị thu, kiểm tra không nhân bản và không lộ metadata. QA-07.

11.03 · 0381 m08_source_rows/m08_story_links, route sources, StoryLinks. test_a_linked_sources_and_private_preparation, snapshot.spec.ts, reveal.spec.ts. Workspace DB 8/8, Reveal 3/3, E2E M08 8/8 và M05 4/4 trên desktop/mobile. Đã thử quyền theo ID, gỡ liên kết không xóa nguồn, thu quyền M02, Goal hoàn tất không tự tạo Moment. Còn đối chiếu các biến thể, purge và review.

11.19 (33fbf17cf6dcf53887a021344e45337817500c94) · M08 Independent Reviewer = ACCEPT (0 CRITICAL/HIGH/MEDIUM, 7 LOW M08-LOW-01..07 khong chan P0). REV-0084..0090 = VERIFIED_FIXED. Quality #798 (52432153019, attempt 1, head_sha 33fbf17cf6dcf53887a021344e45337817500c94) PASS ca 3 job (postgres 29m 43s, application 20m 32s, verify 2s, tong 29m 51s).
<!-- SECTION:NOTES:END -->

