---
id: OS-CGM4VH
title: Stage08.05 — M04 Trip Memories, Recap, M02 Media, M01 Diary and Photobook Draft
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:47.845Z'
updatedAt: '2026-12-25T23:47:46.028Z'
completedAt: '2026-12-25T23:47:46.028Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-50,AC-M04-51,AC-M04-52,AC-M04-53,AC-M04-54
---
# Stage08.05 — M04 Trip Memories, Recap, M02 Media, M01 Diary and Photobook Draft

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-05, P0-M04-07. D20. AC-M04-50..54. TP-17.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Attach M02 Media refs and M01 Diary entries without duplicating originals; Recap computes only authorized actual data and never infers Visits from planned stops.
- [x] #2 Create M01 Travel Photobook Draft from authorized Media/Diary/Visits with explicit consent for private-to-shared use; Trip edits never alter Published books.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
08.05a D20 TP-17 AC50–54 và phần Recap OS-RB5MSZ. Liên kết M02, Diary và tạo Travel Photobook Draft M01 từ nguồn chọn, kiểm tra ACL khi đọc/ghi, không suy Visit, hồi quy liên module và desktop/mobile.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
0346 · TP-17 · test_m04_memories_book_and_authorized_recap PASS cả quyền nguồn, tạo sách có đồng ý, Published bất biến, purge M01 không xóa tệp M02 hoặc lộ nguồn cho B. memories.spec.ts 2/2 desktop/mobile trên DB synthetic, ảnh PNG tạo local qua upload M02 thật, thêm Diary riêng tư, tạo sách và sửa viền ảnh qua M01, xác minh M02/Trip giữ nguyên.
<!-- SECTION:NOTES:END -->

