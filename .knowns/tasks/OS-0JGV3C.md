---
id: OS-0JGV3C
title: Stage15 — Scheduled expired export cleanup (REV-0015)
status: todo
priority: high
labels:
  - stage15
  - m02
  - production-gate
createdAt: '2026-12-30T00:00:00.133Z'
updatedAt: '2026-12-31T01:43:52.512Z'
timeSpent: 0
---
# Stage15 — Scheduled expired export cleanup (REV-0015)

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Chặn bật export production. PO 30/12/2026 tách riêng vận hành từ Stage 04, REV-0015, OS-XH806W. Xem Docs/BuildReports/Stage-04-Media-Library.md, Docs/ReviewFindings/Stage-04-Media-Library.md và Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md. Implementation được review ở b0d39b83. Production chưa xác minh. Chỉ thực hiện sau phê duyệt vận hành riêng.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Xác minh checksum gồm 0161, quyền runtime 0190/0193/0424 và cấu hình bí mật được phê duyệt riêng.
- [ ] #2 Chứng minh lịch phút 17 thực sự chạy thành công, batch chung 1–1000, TTL 24h, orphan, không mất source, job, ZIP còn hạn. SKIPPED hoặc dispatch tay không đủ.
- [ ] #3 Gắn bằng chứng đã che thông tin nhạy cảm, SHA, thời điểm, người xác minh và kết luận độc lập vào hồ sơ Stage 04 trước khi cho phép bật export production.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
31/12/2026 · Stage 15.01 local 0e853b25, source dc6df75f. Đối chiếu git 98863d89 với baseline 0000 (8bad6b17058d9d27df6107251324648889da6e4ff049d34ae7fd867eec78dcbf) + 0001..0004. 0161 = media_library.media_export_jobs + create/list request, 0190 = EXECUTE claim/finish/release expired và orphan, 0193 = queue_media_export_orphan_cleanup, 0424 = upload_lease, reserve_media_export_upload, trigger commit, reclaim và grace. Xem db/modules/media_library/{functions/exports.sql,permissions.sql} và Docs/BuildReports/Stage-15-Operations-Runbook.md. Fresh/replay/upgrade và quyền RPC đạt local. Không chạy chuỗi cũ. Đích chưa duyệt, lịch #70 skipped, chưa đủ AC.

31/12/2026 08:43 ICT · GitHub Actions trên 0e853b25 có thêm schedule #71 (52880541803) skipped. Chưa có bằng chứng chạy cleanup hay retry ở đích, giữ todo.
<!-- SECTION:NOTES:END -->

