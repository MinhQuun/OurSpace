# M02 export cleanup deployment checklist

The scheduled cleanup workflow is in `.github/workflows/media-export-cleanup.yml`. It runs hourly but skips the job until the repository variable `M02_EXPORT_CLEANUP_ENABLED` is set to `true`.

## Configure production

1. Apply the current database migrations through the production migration process. Confirm the `ourspace_runtime` database login exists and has the cleanup RPC grants added by migrations 0190 and 0193.
2. Add these GitHub Actions repository secrets:
   - `M02_EXPORT_DATABASE_URL`: TLS PostgreSQL URL using the `ourspace_runtime` login, with no query parameters or URL overrides.
   - `M02_EXPORT_STORAGE_URL`: HTTPS URL for the production Supabase Storage API.
   - `M02_EXPORT_STORAGE_SERVER_TOKEN`: server-side Storage token. Do not use the publishable/anonymous key.
3. Optionally set repository variable `M02_EXPORT_CLEANUP_BATCH_SIZE` to a positive integer from 1 to 1000. The default is 100.
4. Run **M02 expired export cleanup** with `workflow_dispatch` while the enable variable is still false to confirm the workflow is visible and correctly skipped. Then set `M02_EXPORT_CLEANUP_ENABLED=true` and dispatch it again.
5. Confirm the Actions run succeeds and its log reports bounded expired-artifact/orphan-part counts. Confirm repository failure notifications are enabled so a failed run is visible to the operator. The hourly schedule retries work released after Storage/database errors; expired database leases recover claims after a runner crash.
6. Verify one expired artifact is removed while a still-active artifact, source media, and export job history remain intact. Record the production run and test evidence in `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before marking REV-0015 verified.

## Disable the schedule

Set `M02_EXPORT_CLEANUP_ENABLED` to `false` or remove it. Scheduled and manually dispatched runs then skip the cleanup job. This stops cleanup, so expired objects can accumulate until the workflow is enabled again or an operator runs the approved maintenance path.

The workflow is not enabled by this repository change. Production credentials and an actual production cleanup run are required before REV-0015 can be verified.
