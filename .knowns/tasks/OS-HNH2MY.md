---
id: OS-HNH2MY
title: Stage12.03 — M09 Comments, Replies 2 cấp, Edit Revisions và Soft Delete
status: done
priority: high
labels:
  - stage12,m09,p0
createdAt: '2026-12-29T03:04:49.512Z'
updatedAt: '2026-12-29T05:48:31.911Z'
completedAt: '2026-12-29T05:48:31.911Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - P0-M09-02
  - D05
  - D06
  - D07
  - D08
  - CI-03
  - CI-04
  - CI-05
  - CI-06
---
# Stage12.03 — M09 Comments, Replies 2 cấp, Edit Revisions và Soft Delete

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M09-02 · D05–D08,D23 · CI-03–CI-06 · BR-M09-11–25 · AC-M09-11–30 · Text/emoji/multiline/sanitized link, không HTML/script/attachment, reply 2 tầng giữ reference, Edited + revision history, soft delete root giữ reply hợp lệ.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Chặn body rỗng/chỉ khoảng trắng; hỗ trợ tiếng Việt, emoji, nhiều dòng, link an toàn; không render HTML/script tùy ý
- [ ] #2 Hiển thị 2 cấp; reply vào reply giữ cùng root_id và reply_to_comment_id; không cho reply xuyên target
- [ ] #3 Tác giả sửa theo expected_version tạo revision bất biến và nhãn Edited; xóa mềm root để tombstone trung tính giữ reply hợp lệ; stale edit không hồi sinh comment đã xóa
<!-- AC:END -->

