---
id: OS-WHNT83
title: Stage15 — Export monitoring and retry (REV-0007/REV-0015)
status: todo
priority: high
labels:
  - stage15
  - m02
  - production-gate
createdAt: '2026-12-30T00:00:06.563Z'
updatedAt: '2026-12-31T01:33:00.582Z'
timeSpent: 0
---
# Stage15 — Export monitoring and retry (REV-0007/REV-0015)

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Chặn bật export production. PO 30/12/2026 tách riêng vận hành từ Stage 04, REV-0007/REV-0015, OS-XH806W. Xem Docs/BuildReports/Stage-04-Media-Library.md, Docs/ReviewFindings/Stage-04-Media-Library.md và Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md. Implementation được review ở b0d39b83. Production chưa xác minh. Chỉ thực hiện sau phê duyệt vận hành riêng.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Chỉ định người trực, giám sát heartbeat, backlog, lease, bộ nhớ, lỗi worker và lần cuối cleanup thành công.
- [ ] #2 Có biên nhận cảnh báo khi cố ý gây lỗi trên probe được duyệt, xác minh lần chạy theo lịch tiếp theo retry sau lỗi Storage/DB và không mất dữ liệu.
- [ ] #3 Gắn bằng chứng đã che thông tin nhạy cảm, SHA, thời điểm, người xác minh và kết luận độc lập vào hồ sơ Stage 04 trước khi cho phép bật export production.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
31/12/2026 08:31 ICT. Local 0e853b25, source dc6df75f. Probe một lượt Storage lỗi exit 2 rồi retry riêng dọn 1 expired và 1 orphan, bảo toàn ZIP còn hạn và source. Không phải schedule. Chưa có owner, kênh, biên nhận và quyền. EXTERNAL_BLOCKED. Xem Docs/BuildReports/Stage-15-Operations-Runbook.md.
<!-- SECTION:NOTES:END -->

