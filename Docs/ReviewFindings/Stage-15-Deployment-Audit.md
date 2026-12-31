# Stage 15 — Kiểm tra điều kiện triển khai

31/12/2026 · [Bằng chứng, công cụ và thời lượng](../BuildReports/Stage-15-Deployment-Handoff.md) · [Runbook](../BuildReports/Stage-15-Operations-Runbook.md) · [Lịch sử](History/2026-12-31.md) · [Finding gốc](Stage-04-Media-Library.md)

**Kết luận của reviewer độc lập review_stage15 · NO-GO.** Chấp nhận riêng phần local migration/replay/upgrade, restore, worker nhỏ và retry cleanup thủ công. Đã kiểm chứng cứ chạy lại Auth, nghiệp vụ, M02 và cross-module. Không cấp ACCEPT cho host hoặc phát hành. Mọi dòng dưới đây có cùng source dc6df75f, checkout 0e853b25, Windows/Docker local, người chạy Codex, reviewer review_stage15. Không có run đích để ký. Giữ nguyên 112 VERIFIED_FIXED và 4 FIXED_PENDING_REVIEW, kể cả sau khi bổ sung probe.

| Task / finding | Local ngày 31/12 ICT | Chưa có tại đích, vẫn todo và EXTERNAL_BLOCKED |
| --- | --- | --- |
| OS-4G1B04 / REV-0004 | 08:19 · local_storage và integration_storage, private cả hai bucket, bytes/hash/deny/delete, test:storage 7/7 | Provision và thử A/B với từng key mới, deny public, hash trước và sau, reviewer đích |
| OS-X1B120 / REV-0007 | 08:31 · media_export_worker.py, Next start, rotate/401, retry, reserve, reclaim, ZIP intact. Chỉ restart thủ công | Supervisor một replica, kiểm reboot, heartbeat, chậm hơn timeout và fence concurrency thực |
| OS-VA3EQ0 / REV-0008 | 08:36 · review_stage15 chấp nhận riêng một ZIP 500 MiB qua Next, ACL và Storage local, [đỉnh Next 157,10 MiB](../BuildReports/Stage-15-Deployment-Handoff.md#rss) | ZIP 500 MiB với Storage và ACL thật trên host đích, concurrency một, limit, OOM và headroom. Cần reviewer cho số đo đích |
| OS-0JGV3C / REV-0015 | 08:19 và 08:31 · checksum, quyền, PG 5/5, grace, lease, batch 1, TTL và bảo toàn source/history/ZIP active. Không bật lịch | Secret, phê duyệt scope toàn DB, event schedule thành công và đối soát đúng đối tượng |
| OS-WHNT83 / REV-0007 và REV-0015 | 08:31 · lỗi Storage giả lập, exit 2 rồi hai lượt one-shot khôi phục, không mất source | Người trực, kênh, biên nhận alert và ID lần theo lịch tự retry sau lỗi Storage/DB |

[Workflow cleanup](../../.github/workflows/media-export-cleanup.yml) tại lúc kiểm có 70 run. Ba run schedule gần nhất được trả về gồm [#70](https://github.com/MinhQuun/OurSpace/actions/runs/52837005832) 30/12 20:48:05 UTC, [#69](https://github.com/MinhQuun/OurSpace/actions/runs/52768084877) 14:16:52 UTC và [#68](https://github.com/MinhQuun/OurSpace/actions/runs/52692813339) 06:13:04 UTC, đều skipped. Không suy diễn job chạy mỗi giờ từ biểu thức cron. Không dispatch, không thay secret hoặc variable.

08:43 ICT · Kiểm lại qua GitHub Actions trên 0e853b25, có thêm lượt [#71](https://github.com/MinhQuun/OurSpace/actions/runs/52880541803) với event schedule, completed và kết luận skipped. Chưa có bằng chứng vận hành mới. Hai bài RSS Storage local đã đạt sau khi đủ RAM. Review một job local vẫn giữ nguyên phạm vi.

## Các rủi ro phải kiểm trước khi mở

- Tắt cleanup hoặc poller không chặn POST tạo yêu cầu export. Cần deny tại ingress và xác minh không tăng hàng đợi. Không có xác nhận đã thiết lập trên production.
- Null ACL hoặc mất grant phải fail closed. Chỉ 15/17 bảng M02 có RLS, runtime không đọc/ghi bảng nào trực tiếp. Role owner và pgcrypto trên DB managed phải được thử. Không tự di chuyển extension hay đổi thuật toán token.
- Claim 120 giây, timeout HTTP 150 giây và Storage ghi + đọc lại 30 giây. Một replica vẫn có thể gặp request chồng khi mạng chậm. Retry kết nối khác với failed terminal. Không tăng replica hoặc memory theo số giả lập.
- Không gửi log thô của Hocuspocus vì có thể chứa ID room. Recovery xác minh fixture và journal giới hạn, không chứng minh mọi binding trip-document hoặc failover thật.
- [Kế hoạch OCI](../BuildReports/Stage-15-Oracle-Always-Free.md) là phương án thử chỉ người vận hành. Đã đối chiếu dự toán quota. Chưa chạy trên ARM64. Không dùng profile Python amd64. Chưa có chứng cứ auto-deploy an toàn cho push.

**Để đổi trạng thái** cần đúng SHA và môi trường, thời gian UTC, người vận hành và reviewer, lệnh và số đo đã lọc, expectation/actual, run ID tự động nếu áp dụng, bằng chứng dọn fixture và kết luận từng AC. REV-0007 và REV-0015 cùng phụ thuộc OS-WHNT83.
