---
id: OS-VA3EQ0
title: Stage15 — Export memory and concurrency (REV-0008)
status: todo
priority: high
labels:
  - stage15
  - m02
  - production-gate
createdAt: '2026-12-29T23:59:55.514Z'
updatedAt: '2026-12-29T23:59:57.841Z'
timeSpent: 0
---
# Stage15 — Export memory and concurrency (REV-0008)

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Chặn bật export production. PO 30/12/2026 tách riêng vận hành từ Stage 04, REV-0008, OS-XH806W, OS-DXYG05. Xem Docs/BuildReports/Stage-04-Media-Library.md, Docs/ReviewFindings/Stage-04-Media-Library.md và Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md. Implementation được review ở b0d39b83. Production chưa xác minh. Chỉ thực hiện sau phê duyệt vận hành riêng.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Đo baseline/peak/delta RSS với Storage và ACL thật trên build đích ở 500 MiB, ghi kích thước và thời lượng.
- [ ] #2 Cấu hình giới hạn RAM có dư địa, concurrency một, giám sát OOM và chỉ thay replica sau khi có kiểm chứng riêng.
- [ ] #3 Gắn bằng chứng đã che thông tin nhạy cảm, SHA, thời điểm, người xác minh và kết luận độc lập vào hồ sơ Stage 04 trước khi cho phép bật export production.
<!-- AC:END -->

