---
id: OS-AZA7YD
title: Stage11.04 — M08 Surprise và liên kết bí mật
status: in-progress
priority: high
labels:
  - stage11
  - M08
  - p0
createdAt: '2026-12-27T09:48:13.123Z'
updatedAt: '2026-12-28T01:28:27.660Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
---
# Stage11.04 — M08 Surprise và liên kết bí mật

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M08-04 · AC-M08-31–45,74 · Docs/01 §M08, Docs/ReviewFindings/Stage-11-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Bổ sung Draft, Preparing, Scheduled, Reveal, Open, Cancel, Archive và job retry vào OS-9FD6BT
- [ ] #2 QA 07–08, M02/M06/M07, Teaser allowlist, kiểm tra rò rỉ qua trực tiếp và gián tiếp
- [ ] #3 Đối chiếu từng AC với test synthetic, quyền allow/deny, E2E hai thiết bị và review.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Rà soát WIP tại f7201bea. Bổ sung Draft, Preparing, Scheduled, Reveal, Open, Cancel, Archive và job retry vào OS-9FD6BT. QA 07–08, M02/M06/M07, Teaser allowlist, kiểm tra rò rỉ qua trực tiếp và gián tiếp. Đối chiếu DB, API và UI, chạy hồi quy theo Docs/00 D.1.2.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
11.03 · AC-M08-11–13, 35–40, 68–71,75. Link Moment/Milestone và nguồn riêng cho Surprise theo ID. Tái kiểm tra quyền tại lúc chọn, đọc và mở file. Thử 2 phiên, ACL bị thu, kiểm tra không nhân bản và không lộ metadata. QA-07.

11.03 · 0381 m08_source_rows/m08_story_links, route sources, StoryLinks. test_a_linked_sources_and_private_preparation, snapshot.spec.ts, reveal.spec.ts. Workspace DB 8/8, Reveal 3/3, E2E M08 8/8 và M05 4/4 trên desktop/mobile. QA 07 · B không nhận sources hay dữ liệu riêng M06/M07 sau Reveal, không tìm nguồn hộ A. Còn vòng đời, metadata qua các kênh phụ và review.

11.06 · G4/G7, SM-11,12,18, AC-31–45, QA-07/08. Tách Draft/Preparing, sửa, hẹn và hủy theo version, giới hạn Teaser, worker + kiểm tại request, thông báo, tách Opened khỏi Reveal và Archive riêng. Giữ D35, không làm lộ kế hoạch hoặc quyền M06/M07.

11.06 · 0385–88, m08_plan_surprise, m08_reveal_due, m08_surprise_inbox, m08_surprise_page và m08_surprise_notices. Script Reveal có 4/4 ca, kể cả hai worker và Cancel đồng thời, thông báo M10 trong danh sách và count trước/sau revoke. Bổ sung kiểm tra nguồn thư, ảnh, Capsule trong snapshot.spec.ts. Chưa có review độc lập.

11.06 · AC nội bộ 1 đã có PostgreSQL và E2E. Lượt chạy đến 0388 trên DB mới đạt 8/8 (42,0 s), giữ nguyên cả 3 nguồn sau hủy và Trash. Còn kiểm tra kênh phụ (Home, Activity, analytics), review và Quality.
<!-- SECTION:NOTES:END -->

