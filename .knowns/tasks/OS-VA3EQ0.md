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
updatedAt: '2026-12-31T01:41:40.868Z'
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

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
31/12/2026 08:36 ICT · Source dc6df75f, checkout 0e853b25. Local max15, Next 16.4.6, Storage và PG runtime, 1 poller và 1 job. A HTTP 200 ZIP 524288000 bytes SHA khớp, B RPC 0 / HTTP 404. Next WorkingSetSize 120143872→164732928 (+44589056) byte, complete 20,919 s, hết GET 30,312 s. review_stage15 chấp nhận phạm vi một job local. test:m02:rss:synthetic 1/1, test:m02:rss Storage 1 worker 1 PASS khi lọc, 2 worker chờ đủ RAM. Không thay thế host đích và cgroup/OOM. Xem Docs/BuildReports/Stage-15-Deployment-Handoff.md#rss. EXTERNAL_BLOCKED.

08:40 ICT · RAM phục hồi 2.199.191.552 byte. Chạy riêng test:m02:rss -t 'measures two concurrent maximum exports' 1 PASS trong 65,05 s, ca đơn đã đạt riêng, tổng 2/2 test khác nhau. Mock ACL, 2×524288000 byte, peak 124,6 MiB. Không còn chặn benchmark local, host và OOM vẫn EXTERNAL_BLOCKED.
<!-- SECTION:NOTES:END -->

