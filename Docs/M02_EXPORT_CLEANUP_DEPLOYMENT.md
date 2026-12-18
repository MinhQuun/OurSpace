# M02 export cleanup deployment checklist

The scheduled cleanup workflow is in `.github/workflows/media-export-cleanup.yml`. It runs hourly but skips the job until the repository variable `M02_EXPORT_CLEANUP_ENABLED` is set to `true`.

## Configure production

1. Create the `media-exports` bucket in the production Storage project as **private**. Upload, read back, and delete a dedicated synthetic object with the server credential; do not use a user's media as a provisioning probe.
2. Before applying migrations, compare the deployed `app_migrations.history` checksums with the checked-in migration files. The default local `ourspace` database currently records a different checksum for migration 0161; do not bypass the checksum guard or edit the history row blindly. Resolve any mismatch using the environment's migration/release process, then confirm the `ourspace_runtime` database login has the cleanup RPC grants added by migrations 0190 and 0193.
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
