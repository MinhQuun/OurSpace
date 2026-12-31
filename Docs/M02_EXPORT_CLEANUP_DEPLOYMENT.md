# M02 export cleanup deployment checklist

**31/12/2026 · Stage 15 · EXTERNAL_BLOCKED** · [Các phép thử local và SHA](BuildReports/Stage-15-Deployment-Handoff.md) · [Từng task, review và bằng chứng còn thiếu](ReviewFindings/Stage-15-Deployment-Audit.md) · [Quyền SQL và quy trình](BuildReports/Stage-15-Operations-Runbook.md#sql). Chưa có quyền chạy trên đích. Lịch gần nhất đã kiểm [#71](https://github.com/MinhQuun/OurSpace/actions/runs/52880541803) bị bỏ qua. Cả năm task M02 còn todo, REV-0004/0007/0008/0015 giữ FIXED_PENDING_REVIEW. Giữ tắt export production.

## Production gate · 30/12/2026

**Quyết định PO ngày 30/12/2026**. PO phê duyệt bằng văn bản trong phiên nghiệm thu việc tách riêng vận hành production sau khi reviewer độc lập xác nhận chức năng, bảo mật, ACL, integrity và hồi quy M02. Không miễn P0. Không cho phép deploy, billing, cloud, dữ liệu thật hoặc kích hoạt cleanup. Bốn finding giữ FIXED_PENDING_REVIEW ở tiêu chí gốc. Production EXTERNAL_BLOCKED, chưa được xác minh. Cả năm task sau phải đạt trước khi bật export production.

| Finding MEDIUM | Trách nhiệm Stage 15 | Knowns TODO |
|---|---|---|
| REV-0004 | Provision hai bucket private và probe upload, hash, deny, delete tại đích | [OS-4G1B04](../.knowns/tasks/OS-4G1B04.md) |
| REV-0007 | Worker do host quản lý, restart, health và xoay token | [OS-X1B120](../.knowns/tasks/OS-X1B120.md) |
| REV-0008 | Đo RSS trên host, giới hạn RAM và concurrency một replica | [OS-VA3EQ0](../.knowns/tasks/OS-VA3EQ0.md) |
| REV-0015 | Bằng chứng lịch thật, quyền và dọn đúng đối tượng | [OS-0JGV3C](../.knowns/tasks/OS-0JGV3C.md) |
| REV-0007, REV-0015 | Quan sát, thông báo lỗi và chứng minh retry vận hành | [OS-WHNT83](../.knowns/tasks/OS-WHNT83.md) |

[Stage 04](BuildReports/Stage-04-Media-Library.md) · [Review](ReviewFindings/Stage-04-Media-Library.md). TTL export 24 giờ độc lập với Trash media 30 ngày, backup retention và Full Purge. Không dùng cleanup để xóa dữ liệu nguồn.

The scheduled cleanup workflow is in `.github/workflows/media-export-cleanup.yml`. It runs hourly but skips the job until the repository variable `M02_EXPORT_CLEANUP_ENABLED` is set to `true`.

## Evidence required before activation

Check both private buckets (`media` and `media-exports`) with separate synthetic objects. Compare length, bytes and SHA-256, deny an unprivileged reader, remove only the probe and verify absence. Apply the [database baseline and pending migrations](../db/README.md) and verify the runtime can reserve uploads before starting the new worker. A reservation survives a process crash and has a ten-minute grace period. One batch limit covers both queues. Check active and expired artifacts, missing objects, orphan retry after lease expiry, retention of job history and source media. An export lasts 24 hours. This cleanup never implements the 30-day media Trash, backup retention or Full Purge.

Archive the host, build, monitoring owner, restart and retry evidence, target memory measurements and alert delivery. Record at least one successful **scheduled** run after enabling and the scheduled recovery from a failed pass. A skipped or manually dispatched job does not establish that the schedule works. Production actions below belong to the authorized operator only.

## Configure production

1. Create the `media-exports` bucket in the production Storage project as **private**. Upload, read back, and delete a dedicated synthetic object with the server credential; do not use a user's media as a provisioning probe.
2. Start with an empty application database or verify that `app_migrations.history` contains `0000_ourspace_baseline`. Use the migration runner to verify the ordered baseline and all subsequent checksums. Stop on legacy history or a mismatch. Never replace a recorded checksum. Confirm that `ourspace_runtime` has the [cleanup RPC grants](../db/modules/media_library/permissions.sql) and can call `app_internal.reserve_media_export_upload`.
3. Configure the media export worker as a managed, restart-supervised service. Start with one replica, set `APP_ORIGIN` and the same high-entropy `MEDIA_EXPORT_WORKER_TOKEN` in the app and worker, and monitor its process/retry logs. Do not enable export requests until it can claim and finish a synthetic queued job and recover after a worker restart.
4. Keep worker concurrency at one until current-build RSS is measured on the target's real Storage path. Set a memory limit with headroom above that measurement before enabling 500 MiB exports; do not use concurrent replicas to work around job failures.
5. Add these GitHub Actions repository secrets for the separate cleanup job:
   - `M02_EXPORT_DATABASE_URL`: TLS PostgreSQL URL using the `ourspace_runtime` login, with no query parameters or URL overrides.
   - `M02_EXPORT_STORAGE_URL`: HTTPS URL for the production Supabase Storage API.
   - `M02_EXPORT_STORAGE_SERVER_TOKEN`: server-side Storage token. Do not use the publishable/anonymous key.
6. Optionally set repository variable `M02_EXPORT_CLEANUP_BATCH_SIZE` to a positive integer from 1 to 1000. The default is 100.
7. Run **M02 expired export cleanup** with `workflow_dispatch` while the enable variable is still false to confirm the workflow is visible and correctly skipped. Then set `M02_EXPORT_CLEANUP_ENABLED=true` and dispatch it again.
8. Confirm the Actions run succeeds and its log reports bounded expired-artifact/orphan-part counts. Confirm repository failure notifications are enabled so a failed run is visible to the operator. The hourly schedule retries work released after Storage/database errors; expired database leases recover claims after a runner crash.
9. Verify one expired artifact is removed while a still-active artifact, source media, and export job history remain intact. Record production evidence in `Docs/ReviewFindings/Stage-04-Media-Library.md` and update the summary/status in `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before marking REV-0015 verified.

## Disable the schedule

Set `M02_EXPORT_CLEANUP_ENABLED` to `false` or remove it. Scheduled and manually dispatched runs then skip the cleanup job. This stops cleanup, so expired objects can accumulate until the workflow is enabled again or an operator runs the approved maintenance path.

The workflow is not enabled by this repository change. Production credentials and an actual production cleanup run are required before REV-0015 can be verified.

The bucket, supervised export worker, and target-specific memory limit are also deployment prerequisites. Their production evidence is tracked independently by REV-0004, REV-0007, and REV-0008.
