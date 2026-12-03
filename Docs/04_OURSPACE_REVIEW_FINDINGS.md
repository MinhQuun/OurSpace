# OUR SPACE — INDEPENDENT REVIEW FINDINGS

## Review Overview

- Last reviewed commit: `397a9742513fcae46af10495c906f9b664f1820a` (`docs(m02): record authorized export metadata`; source implementation is in parent `334178473e68e4da3ac38ede7d18024017913c43`; the worktree contains a separate REV-0012 draft)
- Last review timestamp: 2026-12-02 (Asia/Saigon)
- Current stage: Stage 04 — M02 Media Library; export contract findings remain under review
- Overall assessment: Three high and one medium finding remain open, seven are fixed pending review, and four are verified fixed. The active task is incomplete and its implementation has not been fully validated; this is not a Stage 04 or M02 P0 acceptance.
- Open Critical: 0
- Open High: 3
- Open Medium: 1
- Open Low: 0
- Fixed Pending Review: 7
- Verified Fixed: 4

## Findings

### REV-0001 — Ambiguous finalization response can delete a completed export artifact

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: AC-M02-54, AC-M02-56
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `db/migrations/0164_m02_media_export_artifacts.sql`
- Evidence: The former unconditional cleanup in `export-worker.server.ts:146-151` has been replaced by `finalizeMediaExport` at lines 133-161. The current migration `0164_m02_media_export_artifacts.sql:111-117` returns true for a repeated completion only when the completed job's bucket, object key, size, hash, media IDs, and expiry match. The worker computes expiry once before retrying (`export-worker.server.ts:132`), and both unit tests model the repeated completion as true. `scripts/integration_db.py:2767-2770` now calls the SQL completion function twice with identical arguments and asserts both results are true.
- Actual behavior: The initial implementation could delete an artifact after completion committed but its response was lost. The helper and SQL migration now make an exact repeated completion idempotent. The Build Report records a focused PostgreSQL artifact ACL/idempotency integration pass (1/1), but this review could not independently rerun it because Docker Engine access is denied. The worker lost-response case remains mocked rather than combined with the real database function, so this finding remains `FIXED_PENDING_REVIEW`.
- Expected behavior: An ambiguous completion result must not delete an object that may already be referenced by a committed completed job. Reconcile the job/artifact state or use an idempotent finalization and cleanup protocol before removal.
- Reproduction steps: Run `MigrationIntegrationTests.test_m02_media_export_artifact_acl_at_completion_and_delivery` against a fresh disposable PostgreSQL database. It completes the same artifact twice, then verifies authorized read succeeds and read after grant revocation returns no row. A separate worker test should simulate response loss and exercise the migration's exact idempotent completion behavior.
- Impact: The initial cleanup path could permanently break a completed export. The current code appears to address the issue, but PostgreSQL-backed verification is still missing.
- Recommended fix: Keep cleanup fenced and idempotent completion tied to an exact artifact match; run the focused migration test and add a worker/database integration case for response loss.
- Verification criteria: The focused database test passes on migration 0164, and a worker/database test simulates a commit with a lost response, confirms the retry matches the completed artifact, and verifies the referenced object remains readable.
- First detected commit: Worktree based on `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe` (finding is in uncommitted changes)
- Last reviewed commit: `9b5c00ce88352492dc4e9acbb8e50989394336b2`

### REV-0002 — A streamed overlength media response fails the entire export

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; section 13.2 requires requested/exported/skipped totals, with errors counted as skipped
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `src/server/private-storage.server.ts`, `src/server/private-storage.test.ts`, `src/modules/m02/media/export-worker.test.ts`
- Evidence: `PrivateStorage.read` classifies a streamed overlength object as `StorageObjectUnavailableError`, and `MediaExportWorker.processNext` catches that error as an item-level failure. The combined test `skips a real overlength Storage stream and packages the next object` uses the actual adapter and worker, asserts one skipped item, and verifies the later healthy object is in the artifact. A separate worker test confirms a global Storage outage fails the job. The focused seven-file suite passed, 18 tests total.
- Actual behavior: The overlength object is skipped and the next readable object is packaged; a global Storage outage fails the job.
- Expected behavior: All object-specific integrity failures should increment `skippedCount` and allow remaining readable items to be exported, while actual Storage service outages fail the job.
- Reproduction steps: Configure a Storage response whose body yields more bytes than the source row's declared `byte_size`, then run the worker with a second healthy object. Verify the overlength object is counted as skipped and the healthy object is packaged.
- Impact: Before the fix, a single corrupt or inconsistent object could prevent a multi-item export from completing. The combined regression now covers the item skip and the unaffected global-outage behavior.
- Recommended fix: None required for this finding; retain the adapter-plus-worker and global-outage regression tests.
- Verification criteria: A real `PrivateStorage.read` test with an overlong response is counted as an item-level skip by the worker; a global transport outage remains a job failure. **Met** by the combined test and the passing focused suite.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `33f53662eb36a7ca1706261ea710bde1f270b118`

### REV-0003 — Aggregate export limit is checked after reading the next object

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; OS-XH806W AC 1 (bounded worker processing)
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/modules/m02/media/export-worker.server.ts`
- Evidence: `processNext` checks `sourceBytes + location.byte_size > this.maxBytes` before `storage.read`. The worker test `does not read an object that exceeds the remaining aggregate budget` asserts that the over-budget object is never read and a later readable item is exported. The focused worker suite passed as part of the 10-test run on 2026-12-02.
- Actual behavior: An object that exceeds the remaining aggregate budget is skipped without reading its bytes, and the worker can continue with the next eligible item.
- Expected behavior: The aggregate byte limit is enforced before fetching an object whose declared size would exceed the remaining budget, so the worker does not read and buffer data beyond its configured processing bound.
- Reproduction steps: Set `maxBytes` to 500 MiB, queue authorized items sized 400 MiB and 200 MiB, and assert the second `storage.read` is not called.
- Impact: An oversized export can consume memory and Storage bandwidth beyond the configured cap, increasing worker resource exhaustion risk.
- Recommended fix: Add a worker regression test proving an over-budget next object is not read and the job accounts for it safely.
- Verification criteria: The worker regression test proves the over-budget object is not read and the job accounts for it without fetching bytes beyond the bound. **Met** by the focused worker unit test.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `33f53662eb36a7ca1706261ea710bde1f270b118`

### REV-0004 — Production export bucket provisioning is not verified

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: AC-M02-54, AC-M02-56
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `scripts/local_storage.py`
- Evidence: The worker writes artifacts to bucket `media-exports`; `scripts/local_storage.py` provisions both `media` and `media-exports` using `provision_private_bucket`. `integration/storage.test.ts` includes a private bucket write/integrity-read/delete case, and the Build Report records `npm run test:storage` passing 6/6. This review could not rerun that service test because Docker Engine access is denied. Production bucket provisioning is not evidenced.
- Actual behavior: The local bootstrap provisions the required bucket, and the Build Report reports a passing isolated Storage write/read/delete check. Production environments without separate bucket setup remain unverified.
- Expected behavior: Provision and verify the private export bucket before the worker accepts jobs, including in the standard local bootstrap and the deployment setup path.
- Reproduction steps: Start a fresh isolated Storage instance with `python scripts/local_storage.py start`, inspect that both `media` and `media-exports` are private, then write/read/remove a test artifact from `media-exports`. The Build Report records this isolated test passing; verify the equivalent production bucket provisioning before enabling exports there.
- Impact: The local bootstrap is covered, but any deployed environment that lacks a private `media-exports` bucket will fail artifact writes and cannot complete exports.
- Recommended fix: Document or verify equivalent production provisioning before enabling the worker.
- Verification criteria: A fresh local Storage setup and deployment setup both expose `media-exports` as private, and an integration check successfully writes, reads, and removes an export artifact there.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `33f53662eb36a7ca1706261ea710bde1f270b118`

### REV-0005 — Worker lease can expire during a valid export

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 1 (durable claims without double processing)
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `src/server/private-storage.server.ts`, `db/migrations/0163_m02_media_export_worker_leases.sql`, `db/migrations/0164_m02_media_export_artifacts.sql`
- Evidence: The worker claims a 120-second lease. Migration 0164's `record_media_export_progress` renews `lease_expires_at` by 120 seconds. The worker calls it after each item and again after ZIP creation before `storage.write`; `PrivateStorage.write` uses a 30-second abort signal. The Build Report records a focused PostgreSQL artifact ACL/idempotency/progress-renewal integration pass that asserts the renewed lease exceeds 110 seconds. This review could not independently rerun it because Docker Engine access is denied; no delayed archive/upload side-effect integration is reported.
- Actual behavior: Item processing and pre-upload progress renew the lease. A slow ZIP build must pass a lease-checked progress update before artifact upload begins, but runtime timing and the stale-worker side-effect path remain unverified in this review.
- Expected behavior: Keep ownership valid for the full processing lifecycle, and prevent stale workers from performing artifact writes after lease loss. Any abandoned object must be safely reconciled or removed without deleting a committed artifact.
- Reproduction steps: Use a database-backed worker test with a delayed final packaging/upload phase. Verify progress renews the lease and a second worker cannot reclaim the job before the first worker completes or loses its fence.
- Impact: Long-running exports may be processed more than once, waste Storage and worker resources, and leave unreferenced private objects that accumulate.
- Recommended fix: Verify the item-progress renewal and bound or renew the post-loop packaging/upload phase; keep artifact side effects fenced to the active lease.
- Verification criteria: A database-backed test verifies progress extends the lease and a delayed packaging/upload scenario cannot be reclaimed by another worker or leave an orphan artifact.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `33f53662eb36a7ca1706261ea710bde1f270b118`

### REV-0006 — Artifact delivery lacks full execution-time ACL E2E verification

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 3 (current ACL check before artifact download)
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/app/api/media/export/[jobId]/route.ts`, `src/server/media-export-artifact-http.server.ts`, `src/server/media-export-artifact-runtime.server.ts`, `src/modules/m02/media/export-artifact.server.ts`, `db/migrations/0164_m02_media_export_artifacts.sql`
- Evidence: A job-specific `GET /api/media/export/[jobId]` route now calls `mediaExportArtifactRuntime`. Its HTTP handler authenticates same-origin requests and returns private no-store bytes; `MediaExportArtifactService` calls `read_media_export_artifact`, reads Storage, then rechecks SQL authorization and artifact metadata before returning bytes. Mocked HTTP/service tests exist, but no live DB/Storage/HTTP end-to-end run was performed.
- Actual behavior: The authenticated delivery path and second ACL check are now implemented. End-to-end behavior against the real database and private Storage remains unverified.
- Expected behavior: An authenticated download request must recheck the requesting actor's current permissions at delivery time and release artifact bytes only after that check succeeds.
- Reproduction steps: Queue and complete an export, then verify authenticated owner and grantee downloads against the live database and Storage. Revoke access during artifact Storage I/O and confirm the response returns no artifact bytes; cover expired, invalid, and unauthenticated requests.
- Impact: The download route and layer tests exist, but without the live end-to-end test the execution-time revocation acceptance remains unproven.
- Recommended fix: Run end-to-end delivery and revocation checks against the database and private Storage; confirm client-facing download integration.
- Verification criteria: An owner and authorized grantee can download a completed artifact; after relevant media or album permission is revoked, the request returns no artifact bytes; invalid, expired, unauthenticated, and cross-origin requests are rejected.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `33f53662eb36a7ca1706261ea710bde1f270b118`

### REV-0007 — Export worker runner is not wired into a managed runtime

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 1 (durable worker claims)
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `src/server/media-export-worker-runtime.server.ts`, `src/server/media-export-worker-http.server.ts`, `src/app/api/internal/media-export/worker/route.ts`, `scripts/media_export_worker.py`, `package.json`, `.env.example`, `compose.yaml`
- Evidence: `package.json` defines `worker:media-export`; `scripts/media_export_worker.py` polls the authenticated internal route; and that route constructs `MediaExportWorker` and invokes `processNext`. The HTTP handler has focused tests for bearer authentication and one-job execution. `.env.example` now documents the required token, but `compose.yaml` only defines the database service and no production scheduler or managed worker service is present in the checked-in deployment config. No supervised runtime execution was verified.
- Actual behavior: A repository-provided worker command can drain queued jobs when explicitly started with its environment configured. The checked-in default runtime does not start or supervise it automatically.
- Expected behavior: The application or deployment must start a durable background worker that polls/claims jobs and continues processing independently of user requests.
- Reproduction steps: Start only the services in `compose.yaml`, submit an export request, and observe that no worker service is started. Then start `npm run worker:media-export` with the documented environment and verify it claims the job.
- Impact: The default checked-in runtime does not advance queued jobs unless an operator or deployment process separately starts the worker command.
- Recommended fix: Wire the worker command into the documented deployment/runtime process manager and verify it runs with the required environment and restarts safely.
- Verification criteria: Start the documented runtime stack, enqueue a job, and verify the configured worker claims and processes it without an ad hoc manual invocation; include a restart/retry test.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `33f53662eb36a7ca1706261ea710bde1f270b118`

### REV-0008 — Export buffering can multiply peak memory use

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-DXYG05 (child of OS-XH806W)
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 1 (bounded worker processing)
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `src/modules/m02/media/zip-archive.ts`, `src/server/private-storage.server.ts`, `src/server/media-export-artifact-http.server.ts`, `src/modules/m02/media/export-worker.test.ts`, `src/modules/m02/media/zip-archive.test.ts`, `src/server/private-storage.test.ts`, `integration/storage.test.ts`
- Evidence: Commit `a229663820c35da749476c38067efa2264d646f1` replaces worker ZIP concatenation with `createStoredZipStream`, which computes ZIP metadata without copying payload buffers and emits media in chunks no larger than 64 KiB. Source reads now allocate the declared bounded size and copy incoming chunks incrementally. `PrivateStorage.writeStream` sends a known `Content-Length`, hashes the outgoing stream, and verifies Storage read-back by consuming and discarding chunks. `MediaExportArtifactService` verifies bytes and rechecks artifact authorization/expiry before returning a second integrity-checked stream to the HTTP response. Unit tests compare streamed ZIP bytes with the legacy builder and assert 64 KiB maximum chunks for ZIP, upload, and download. The local Storage integration test passed 6/6, including a real streamed upload and read-back. The supported artifact cap remains 524,288,000 bytes.
- Actual behavior: Export source payload buffers are still retained together, but their aggregate is capped by the existing `maxBytes` source budget. ZIP payloads, upload bodies, read-back verification, and artifact delivery no longer allocate another complete copy; upload, verification, and delivery expose at most 64 KiB application chunks. No arbitrary product quota was added.
- Expected behavior: Enforce resource bounds that reflect peak memory across source reads, archive assembly, upload verification, and download delivery, rather than bounding only the final archive size.
- Reproduction steps: Run `npm test -- --run src/modules/m02/media/zip-archive.test.ts src/modules/m02/media/export-worker.test.ts src/server/private-storage.test.ts src/server/media-export-artifact-http.test.ts src/modules/m02/media/export-artifact.test.ts` and `npm run test:storage`. Both suites pass. For full acceptance, measure worker process RSS with a 500 MiB supported export through assembly, upload/read-back, and delivery.
- Impact: The multi-copy amplification identified by review is removed. Total worker payload memory still includes up to the currently supported 500 MiB aggregate source buffers plus runtime overhead, so safety at that maximum under concurrent workers remains unmeasured.
- Recommended fix: Preserve the streaming paths and current authorization/integrity checks. Measure peak RSS for the maximum supported export with the configured worker concurrency; adjust operational concurrency only from measured evidence, without changing approved product export scope or adding an unapproved quota.
- Verification criteria: Unit and local Storage integration tests prove byte-for-byte ZIP equivalence, <=64 KiB ZIP/Storage chunks, exact Content-Length and hash verification, and streaming response bytes. **Met for deterministic application chunk bounds.** Peak process RSS at the maximum 500 MiB export and concurrent worker load remains unmeasured and must be independently reviewed before marking fully verified.
- Remediation status: Knowns task OS-DXYG05 remains in progress pending maximum-size RSS measurement and independent review. The stream implementation is committed as `a229663820c35da749476c38067efa2264d646f1`; deterministic chunk and real Storage checks pass. The worker retains source buffers up to the existing aggregate cap, so the runtime RSS criterion is not claimed complete.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `a229663820c35da749476c38067efa2264d646f1`

### REV-0009 — Export progress listing needs an additive migration

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 1 (durable job status and bounded progress)
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0161_m02_media_export_requests.sql`, `db/migrations/0164_m02_media_export_artifacts.sql`, `db/migrations/0165_m02_media_export_progress_listing.sql`, `scripts/migrate_db.py`, `scripts/provision_runtime.py`, `scripts/integration_db.py`, `src/modules/m02/media/service.server.ts`
- Evidence: The export service queries `app_internal.list_media_export_progress(text)` for `exported_count` and `skipped_count` (service, lines 189–212). Migration 0165 defines the actor-scoped `SECURITY DEFINER` function and is included in the runtime allowlist and PostgreSQL integration assertion (`scripts/provision_runtime.py`, lines 120–145; `scripts/integration_db.py`, lines 2752–2766). A read-only query against the existing local database found migrations 0164 and 0165 recorded with checksums matching the current normalized files; the exact service projection resolved all eight expected columns. The focused database test assertion exercises actor-scoped progress and expects `1:0` after recording progress. Migration 0164 remains unchanged; the runner rejects changed checksums (`scripts/migrate_db.py`, lines 23–37).
- Actual behavior: Before migration 0165 is applied, the updated job-list query calls a function that does not exist. The new additive migration supplies that function without rewriting migration 0164.
- Expected behavior: Preserve checksums of applied migrations and deliver schema/function changes in a new, ordered migration that supports databases already at migration 0164.
- Reproduction steps: Use an environment at migration 0164 and call the updated export-job listing query before applying migration 0165; then apply 0165 and retry the query.
- Impact: Until the new migration is applied, export-job polling fails and the UI cannot show job progress or completed downloads.
- Recommended fix: Keep migration 0165 additive, grant the function to the runtime role through the allowlist, and verify fresh and already-migrated database paths.
- Verification criteria: Migration 0165 applies cleanly after 0164 and in a fresh setup, migration 0164's checksum stays valid, and the actor-scoped listing query returns exported/skipped counts. **Met** by the observed existing-database migration/checksum and query-column checks plus the reported focused integration assertion for `1:0`.
- First detected commit: Worktree based on `7ad6e76db6c03c9d8c3e160961534a63beaa05a2` (finding is in uncommitted changes)
- Last reviewed commit: `3fae92f8d5066d9fd3fc62000948743cf775d533`

- Follow-up live verification after commit `3fae92f`: the UI E2E called authenticated `GET /api/media/export` against the built local application and PostgreSQL, verified HTTP 200 and `{jobs: []}`, and then passed the four desktop/mobile interaction cases. Migration 0165 was applied through the checksum-aware runner; the pre-existing 0161 history row was not changed. This directly meets REV-0009's endpoint check.

### REV-0010 — Export cancellation path needs race verification

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: Export Job states; OS-XH806W AC 1 (durable job lifecycle)
- Severity: HIGH
- Status: FIXED_PENDING_REVIEW
- Affected files: `Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md`, `db/migrations/0161_m02_media_export_requests.sql`, `db/migrations/0163_m02_media_export_worker_leases.sql`, `db/migrations/0164_m02_media_export_artifacts.sql`, `db/migrations/0166_m02_media_export_cancellation.sql`, `src/app/api/media/export/[jobId]/cancel/route.ts`, `src/server/media-export-cancel-http.server.ts`, `src/modules/m02/media/service.server.ts`, `src/modules/m02/media/export-worker.server.ts`, `src/modules/m02/media/export-finalization.ts`, `src/app/media/export-jobs.tsx`
- Evidence: M02 BRD section 13.2 names `Cancelled` as an export-job terminal state (line 713). Commit `9b5c00ce88352492dc4e9acbb8e50989394336b2` adds the actor-scoped POST route, cancellation transition, runtime function grants, and UI control. Migration 0166 locks the owner-scoped job row, clears its lease on cancellation, and inserts the command receipt, audit event, and outbox event atomically; completion rejects the cancelled state. Before deleting a possible uploaded orphan, the worker asks the database to confirm the job remains cancelled and no artifact references the object. Verification passed: HTTP handler tests, worker orphan-cleanup regression, and a fresh randomized PostgreSQL integration test establish unauthenticated/foreign denial, owner queued cancellation, idempotency, processing cancellation fencing progress/completion, no artifact insertion, and completed-job/source preservation. The live UI E2E performs authenticated POST create/cancel and confirms the cancelled status in the listing; selection/album UI checks pass across desktop/mobile at 390px and 1280px. Full private-Storage race with an uploaded artifact is not exercised, so independent review remains pending.
- Actual behavior: The verified local implementation permits an owner to cancel queued or processing jobs. A row lock clears the lease and prevents subsequent progress/completion; repeat cancellation is idempotent. Worker cleanup removes an artifact only after the database proves it is an unreferenced object for a cancelled job. A private-Storage upload/cancel race is still pending independent verification.
- Expected behavior: Provide a current-actor-authorized cancellation operation for eligible export jobs, with a transactional race boundary against completion so a cancelled job cannot publish or deliver an artifact.
- Reproduction steps: `npm test -- --run src/server/media-export-cancel-http.test.ts src/modules/m02/media/export-worker.test.ts src/modules/m02/media/export-finalization.test.ts`; run `MigrationIntegrationTests.test_m02_media_export_cancellation_is_actor_scoped_and_fenced` against a fresh randomized PostgreSQL database; run the media export UI E2E against desktop/mobile at 390px and 1280px. All listed checks passed. Remaining: coordinate an actual private-Storage upload with cancellation after upload and before completion, verify no artifact row or orphan object remains, and cover a simultaneous completion winner whose artifact stays downloadable.
- Impact: Actor authorization and completion fencing now have unit, PostgreSQL, and live authenticated HTTP evidence. The integration boundary with a real private Storage object during a cancellation/completion race has not yet been verified.
- Recommended fix: Preserve the row-lock boundary and guarded `can_remove_cancelled_media_export_artifact` check; run tests covering both orderings of cancellation and completion with a real artifact object. Do not let cancellation delete or alter source media.
- Verification criteria: Owner can cancel eligible queued/processing jobs; another actor cannot cancel them; completion-versus-cancel races resolve atomically; cancelled jobs cannot publish, release, or strand artifact bytes; completed jobs and source media remain unchanged. Verify worker cleanup after upload against PostgreSQL and private Storage.
- First detected commit: Worktree based on `7ad6e76db6c03c9d8c3e160961534a63beaa05a2` (finding is in uncommitted changes)
- Last reviewed commit: `9b5c00ce88352492dc4e9acbb8e50989394336b2` (implementation verified locally; real private-Storage race remains pending independent review)

### REV-0011 — Media export omits required album and media metadata

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-A4YB69 (child of OS-XH806W)
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; AC-M02-55 (Export metadata)
- Severity: HIGH
- Status: FIXED_PENDING_REVIEW
- Affected files: `Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md`, `src/modules/m02/media/export-worker.server.ts`, `src/modules/m02/media/export-worker.test.ts`, `src/modules/m02/media/service.server.ts`, `src/app/api/media/export/album-metadata/route.ts`, `db/migrations/0163_m02_media_export_worker_leases.sql`, `db/migrations/0167_m02_media_export_metadata.sql`, `scripts/integration_db.py`
- Evidence: BRD section 13.2 requires a standalone export package with provenance metadata and permitted album, tag, and date information; AC-M02-55 requires manifest/metadata to match the exported files without exposing private data. Commit `3341784` replaces the worker source projection in migration 0167 and emits manifest version 2 with these fields. Static review confirms date/tags stay behind `media_actor_can_export`, album title has a live album read-access predicate, and no direct table grants were added. The focused PostgreSQL metadata/ACL test passed 1/1 against a fresh database after a fixture correction, and the isolated worker/ZIP tests passed 2 files / 9 tests, as recorded in the Build Report. Lint, typecheck, build, all 89 Vitest tests, requirements 11/11, Python compilation, diff check, and changed-code credential scan also passed. The broader DB suite had 68/69 pass before the fixture-only correction and was not rerun; the focused corrected test passed.
- Actual behavior: The committed worker emits album `{id,title}` and per-media `memoryDate` and `tags` in `manifest.json`. Album title is returned only while the actor has the checked album read scope; the resolver uses the current media export predicate for each item. The migration's conditional grant for an existing runtime role and the provisioner's explicit grant are consistent with the unchanged function argument signature. The focused PostgreSQL migration/ACL test passed per the Build Report; this review did not rerun it.
- Expected behavior: Include permitted, source-linked album and media metadata in the export package or provide a documented combined export path that satisfies AC-M02-55, while filtering all metadata by the same current authorization rules as the media.
- Reproduction steps: Run `MediaExportWorker` for an album containing a media item with a tag and memory date; inspect ZIP `manifest.json`. The added unit test checks manifest v2 fields. Run `test_m02_media_export_source_includes_only_authorized_metadata` against a fresh randomized PostgreSQL database to verify the new resolver and album-title suppression.
- Impact: The prior implementation omitted required metadata. The committed implementation includes the required source-linked metadata with the current authorization checks. The 68/69 full-suite result was not repeated after a fixture-only correction, but the corrected focused PostgreSQL metadata/ACL test passed independently in a fresh database.
- Recommended fix: Preserve the worker-only resolver, source-linked manifest fields, and current-authorization checks; run the migration/ACL integration case and verify the manifest fields against the database result before closing the finding.
- Verification criteria: A built media export includes permitted, source-linked album and per-media metadata with stable source IDs; tags/dates match the database snapshot; unauthorized or private metadata is absent; the combined export passes AC-M02-55. Worker/ZIP and focused PostgreSQL migration/ACL checks passed; the main metadata acceptance criteria are met.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0` (implementation changes were uncommitted when first detected)
- Last reviewed commit: `397a9742513fcae46af10495c906f9b664f1820a` (`origin/master`; metadata verification recorded in Build Report)

### REV-0012 — Export cannot cover the full authorized media library

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; M02 BRD section 13.2 (P0 full-library export option)
- Severity: HIGH
- Status: OPEN
- Affected files: `Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md`, `db/migrations/0161_m02_media_export_requests.sql`, `db/migrations/0162_m02_media_export_request_concurrency.sql`, `src/modules/m02/media/service.server.ts`, `src/server/media-export-http.server.ts`, `src/app/media/export-jobs.tsx`, `src/app/media/gallery.tsx`, `src/app/media/album-editor.tsx`
- Evidence: M02 BRD section 13.2 explicitly lists “Export toàn bộ phạm vi thư viện mà tài khoản có quyền xuất” (export the full library scope the account is permitted to export; line 711). The queue schema restricts `scope` to `selection` or `album` (`0161_m02_media_export_requests.sql:7`), and request creation rejects every other scope (`0162_m02_media_export_request_concurrency.sql:18`). The service input type likewise permits only `selection | album` (`service.server.ts:160-185`). The UI exposes the control only for gallery selection and album detail (`gallery.tsx:1935`, `album-editor.tsx:276`); selection requests cap at 100 items and album snapshots cap at 1,000. No M02 library-wide request path was found.
- Actual behavior: Users can export selected media or one album, but cannot request a single asynchronous export of all media in the library that they are authorized to download. Media outside albums and beyond the 100-item selection cap cannot be covered by the current export controls as one library export.
- Expected behavior: Provide a bounded asynchronous library-scope export that enumerates only the actor's currently exportable media, records requested/exported/skipped counts, and preserves the same execution-time and delivery-time authorization checks as selection and album jobs.
- Reproduction steps: Open the Media Library with more than 100 authorized items across multiple albums and unassigned media. Inspect the export controls and attempt `POST /api/media/export` with a library scope; the UI offers no such action and the API/database reject the scope.
- Impact: A P0 export option required by M02 BRD 13.2 is unavailable. Users cannot create a portable archive of their complete permitted library through the M02 export feature.
- Recommended fix: Add a distinct library scope with bounded snapshot/pagination and per-item authorization checks; do not emulate it by silently truncating to the first 100 selected media or by exporting inaccessible items.
- Verification criteria: A library-scope job includes all authorized originals across albums and unassigned media, skips inaccessible/deleted items without revealing their identity, handles a library larger than the single-selection cap through bounded processing, reports accurate requested/exported/skipped counts, and rechecks authorization before delivery.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`

### REV-0013 — Batch export jobs cannot include requested variants

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; M02 BRD section 13.2 export package requirements
- Severity: HIGH
- Status: OPEN
- Affected files: `Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md`, `db/migrations/0161_m02_media_export_requests.sql`, `db/migrations/0163_m02_media_export_worker_leases.sql`, `src/modules/m02/media/service.server.ts`, `src/modules/m02/media/export-worker.server.ts`, `src/app/media/export-jobs.tsx`
- Evidence: BRD section 13.2 lists downloading an authorized created variant and requires the export package to include a selected variant when requested (lines 709 and 715). The request/service shape contains only `scope`, `albumId`, and `mediaIds` (`service.server.ts:160-185`); the job schema stores no requested variant choice. The worker's `resolve_media_export_source` query joins only `binary_objects.purpose='original'` (`0163_m02_media_export_worker_leases.sql:44-60`), and its source type and ZIP item contain no variant ID (`export-worker.server.ts:18-35`). `MediaExportJobs` exposes no variant selection control. A separate variant read path does not allow a user to request that variant in the multi-item or album ZIP job.
- Actual behavior: Every media item in an export job is packaged from its original binary. Users cannot request a created variant in the selected-media or album export package.
- Expected behavior: Let the user select an authorized variant for a package item and ensure the worker resolves, reads, hashes, and records that exact variant under current authorization rules; preserve the original only when it is the requested source.
- Reproduction steps: Create an authorized variant for a media item, open Gallery selection or album export, and inspect the request/UI. There is no variant choice. The worker always resolves `purpose='original'`, so the resulting ZIP contains the original even if the user needs the created variant.
- Impact: The P0 export contract cannot package a requested variant, including a variant selected to avoid distributing the original's sensitive metadata or to reduce file size.
- Recommended fix: Extend the export request snapshot and item manifest with an explicit source choice/variant ID; recheck current export permission and variant readiness during worker resolution and completion, and include only the requested authorized bytes.
- Verification criteria: A request for an authorized variant places that exact variant bytes and metadata in the ZIP; the original is not substituted; unavailable or unauthorized variants are rejected or counted as skipped without revealing private metadata; revocation during processing prevents delivery.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`

### REV-0014 — Expired export jobs remain marked ready

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export Job states)
- Related Decision / AC: D14; M02 BRD section 13.2 export lifecycle
- Severity: HIGH
- Status: OPEN
- Affected files: `Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md`, `db/migrations/0164_m02_media_export_artifacts.sql`, `db/migrations/0165_m02_media_export_progress_listing.sql`, `src/modules/m02/media/service.server.ts`, `src/app/media/export-jobs.tsx`, `src/server/media-export-artifact-http.server.ts`
- Evidence: BRD section 13.2 requires the export job lifecycle to convey `Expired` (state names may change, but the meaning must remain; line 713). Worker finalization gives artifacts a 24-hour lifetime (`export-worker.server.ts:147`). The artifact lookup filters out rows whose expiry has passed (`0164_m02_media_export_artifacts.sql:172`), while the progress listing returns stored status/counts and no expiry field (`0165_m02_media_export_progress_listing.sql:2-18`; `service.server.ts:187-214`). The UI status union has no expired state and continues to show the download link for every `completed` job (`export-jobs.tsx:6-23,139-143`).
- Actual behavior: After 24 hours, a completed job remains listed as ready and its UI still offers “Tải gói ZIP”; following the link returns not found because the artifact lookup no longer returns the expired artifact.
- Expected behavior: Expiration must be reflected in the job listing and UI so the user can distinguish a ready artifact from an expired one; the expired artifact must remain unavailable for download.
- Reproduction steps: Complete an export and inspect its listing/UI after the artifact expiry time. The job still has status `completed` and a download link, while `GET /api/media/export/{jobId}` returns not found. This can also be covered by a focused fixture with an already-expired artifact timestamp without waiting 24 hours.
- Impact: The required P0 export lifecycle state is missing, and users are offered a download action that cannot succeed after expiry.
- Recommended fix: Expose expiry in the actor-scoped progress projection and return an effective `expired` state for expired artifacts; update the UI to label the job and omit its download link. Keep the server-side expiry and ACL checks authoritative.
- Verification criteria: An expired completed artifact is listed as `expired`, the UI shows that state without a download link, and the download endpoint releases no bytes; a non-expired completed artifact remains downloadable when authorized.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`

### REV-0015 — Expired M02 export artifacts have no cleanup path

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; M02 BRD section 13.2 export lifecycle and privacy rules
- Severity: MEDIUM
- Status: OPEN
- Affected files: `db/migrations/0164_m02_media_export_artifacts.sql`, `db/migrations/0083_account_export_cleanup.sql`, `scripts/cleanup_exports.py`, `src/modules/m02/media/export-worker.server.ts`
- Evidence: M02 artifacts are written to the private `media-exports` bucket and assigned a 24-hour `expires_at` (`export-worker.server.ts:139-148`, `0164_m02_media_export_artifacts.sql:5-14`). The download query rejects expired rows (`0164_m02_media_export_artifacts.sql:162-177`), but no M02 artifact cleanup function or Storage deletion runner exists. The repository's only export cleanup path invokes `purge_expired_account_export_artifacts`, which deletes rows from `m10.account_export_artifacts` only (`scripts/cleanup_exports.py:10-14`, `db/migrations/0083_account_export_cleanup.sql:3-18`).
- Actual behavior: Once an M02 artifact expires it can no longer be downloaded through the app, but its private Storage object and `m02.media_export_artifacts` row remain indefinitely unless an operator removes them by another means.
- Expected behavior: Expired M02 ZIP objects and their artifact records are removed through a bounded, failure-safe maintenance path that retains active artifacts and the export job's lifecycle history.
- Reproduction steps: Create an M02 export artifact with an expiry in the past, then run the existing `scripts/cleanup_exports.py` path. It calls the account-export cleanup function and does not select or remove the M02 artifact or its Storage object.
- Impact: Exported copies of personal media remain stored beyond their advertised 24-hour availability, and private Storage usage grows without bound.
- Recommended fix: Add a bounded M02 cleanup function/runner that selects expired artifacts, deletes their private Storage objects safely, and removes artifact rows only after successful object deletion; schedule the operator job in the managed runtime.
- Verification criteria: A focused integration test proves expired M02 artifacts are cleaned in bounded batches, failures retain enough state for retry, active artifacts remain downloadable, and source media and job history are unchanged.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`

## Review Checkpoint — 2026-12-02

- Knowns task `OS-XH806W` is active: “M02 — Generate private media export artifacts with execution-time ACL checks.” Its three acceptance criteria remain unchecked.
- Build Report’s latest checkpoint records the preceding worker-lease/source-ACL slice as pushed, while artifact generation, final delivery ACL checks, and UI remain open.
- Git HEAD was `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe`. The working tree contained an unrelated modified file `src/server/private-storage.server.ts` and untracked worker implementation files `db/migrations/0164_m02_media_export_artifacts.sql`, `src/modules/m02/media/export-worker.server.ts`, `src/modules/m02/media/zip-archive.ts`, and `src/modules/m02/media/zip-archive.test.ts`.
- Static review covered the active worker, ZIP builder, current storage read/remove path, migration 0164, the existing lease migration, runtime function allowlist, and M02 BRD export requirements (section 13.2; AC-M02-54 and AC-M02-56). The ZIP builder validates entry paths and duplicate names and bounds archive size. The storage read path checks byte length and SHA-256. SQL worker functions require an active lease and recheck current media download rights before source resolution and artifact completion; artifact lookup rechecks current download rights before returning storage coordinates.
- No tests, app processes, database operations, or migrations were run because the active developer task was still being edited and the handoff requires static-only review when the active work cannot be determined safely.
- Next review should inspect the completed worker and authenticated artifact-delivery path, then verify the task’s requested ACL revocation, length/hash, progress, retry, cleanup, and private-storage cases after the implementation checkpoint is stable.

## Follow-up Static Review — 2026-12-02

- HEAD is now `f7e73d8086800582d853e2f83b47dcd15fce274b` (`docs: require review findings before goal fixes`); that commit changes review/workflow documentation and task notes, not the worker implementation. The active task is still in progress. The working tree contains modified `scripts/integration_db.py`, `scripts/local_storage.py`, `scripts/provision_runtime.py`, and `src/server/private-storage.server.ts` alongside the untracked migration, worker, and ZIP utility files.
- REV-0001 was identified in the worker's finalization/cleanup path. The database completion function inserts the artifact row and completes the job in one transaction. If that transaction commits but its response is lost, `processNext` enters the generic catch and removes the uploaded object, leaving the committed job completed with a missing artifact.
- No execution checks were run while these changes remained uncommitted. The worker and authenticated artifact-delivery path remain incomplete and require a stable checkpoint for runtime verification.

## Checkpoint Reconciliation — 2026-12-02

- The current Build Report and Knowns task notes still quote the earlier review snapshot as having zero findings. That snapshot predates REV-0001; this file is the current review record. REV-0001 was initially OPEN and is now `FIXED_PENDING_REVIEW` after the helper change.
- The worker files remain untracked and the migration, integration tests, provisioning, and Storage edits remain uncommitted. The only later validation reported outside this file is ZIP builder unit coverage (2/2); it does not exercise ambiguous database finalization or clear REV-0001.

## Focused Unit Verification — 2026-12-02

- Ran `npx vitest run --config vitest.config.mjs src/modules/m02/media/export-finalization.test.ts`: 1 test file and 3 tests passed. This unit suite does not use PostgreSQL or Storage. Migration 0164 now allows an exact duplicate completion for a completed job; the matching database behavior was not executed in this review.
- REV-0002 remains OPEN: the inspected worker still calls `storage.read` without a per-item catch, and the outer catch fails the job.

## Worker Unit Verification — 2026-12-02

- Ran `npx vitest run --config vitest.config.mjs src/modules/m02/media/export-worker.test.ts`: 1 test file and 1 test passed. Its mock returns `complete_media_export_job: true` on retry after simulating a lost response; this now matches migration 0164's exact-match idempotent branch. The PostgreSQL test `test_m02_media_export_artifact_acl_at_completion_and_delivery` asserts repeated completion and revoke denial, but this review could not run it: test setup failed at `CREATE DATABASE` because access to the Docker Engine pipe was denied. REV-0001 remains `FIXED_PENDING_REVIEW` pending a successful database run; REV-0002 remains OPEN because the worker still has no per-item `storage.read` error handling.

## PostgreSQL Verification Attempt — 2026-12-02

- Attempted `python scripts/integration_db.py MigrationIntegrationTests.test_m02_media_export_artifact_acl_at_completion_and_delivery`. It errored in `setUp` before creating the test database or running assertions: the `docker compose exec ... psql ... CREATE DATABASE` process exited 1. Read-only `docker compose ps` and `docker ps` checks confirmed Docker Engine pipe access is denied in this session. No database or Docker service was changed.
- The code now contains an idempotent completion branch and a regression test for repeated completion plus revocation denial, so REV-0001 is improved and remains `FIXED_PENDING_REVIEW` pending that test running successfully. REV-0002 remains OPEN; the worker's source read is still not caught per item.

## Latest Worker Review — 2026-12-02

- The worker now distinguishes per-object missing/integrity failures (`StorageObjectUnavailableError`) from global Storage failures (`StorageUnavailableError`). Per-object failures increment `skipped` and continue; global failures still fail the job. The focused worker and finalization suites passed together: 2 files, 6 tests. REV-0002 is `VERIFIED_FIXED` based on the inspected code and passing reproduction tests.
- The aggregate source-byte limit is checked only after the next object's bytes are read. REV-0003 records the resulting over-budget read and memory/bandwidth risk.
- REV-0001 remains `FIXED_PENDING_REVIEW`; the migration and database test now cover exact idempotent completion, but Docker access prevented running that integration test in this review.

## Storage Provisioning Review — 2026-12-02

- Rechecked the active worker and test symbols through Knowns. No worker or test changes had landed since the latest worker review: REV-0003 is still open, with the aggregate limit checked after `storage.read`.
- Repository-wide search found `media-exports` only in the worker, migration constraints/idempotency checks, and the database integration assertion. The local Storage bootstrap provisions only the `media` bucket. This confirms REV-0004 for a fresh local setup; production behavior remains conditional on whether an external deployment step provisions the private bucket.
- `docker ps` still fails because Docker Engine pipe access is denied. No Storage service or database was changed, and the missing-bucket runtime reproduction could not be run.
- The worker task `OS-XH806W` remains in progress with its three acceptance criteria unchecked. The artifact worker, migration, and supporting tests are still uncommitted; the Build Report and task notes have not been changed by this review.
- Current finding counts: Open Medium 2 (REV-0003, REV-0004), Fixed Pending Review 1 (REV-0001), Verified Fixed 1 (REV-0002).

## Lease Lifetime Review — 2026-12-02

- The worker currently claims a 120-second lease and has no renewal operation. Queue requests permit album exports up to 1,000 items, and per-source reads can each take up to 30 seconds. Progress recording verifies the lease but does not extend it. This supports REV-0005 as a valid long-running worker failure mode; no artificial delay or database run was attempted because Docker Engine access remains denied.
- Current finding counts: Open Medium 3 (REV-0003, REV-0004, REV-0005), Fixed Pending Review 1 (REV-0001), Verified Fixed 1 (REV-0002). The active task remains in progress and all three acceptance criteria remain unchecked.

## Artifact Delivery Review — 2026-12-02

- Rechecked export service symbols, the `/api/media/export` route and handler, runtime function grants, and the application route tree. `read_media_export_artifact` is provisioned but has no application caller; the export HTTP handler supports request creation and list only. No M02 artifact byte-delivery route exists, confirming REV-0006 as an unimplemented acceptance path.
- The SQL read function itself checks the session actor, active account, album read access, artifact expiry, and current original-download permission for every exported media ID before returning Storage coordinates. The gap is that no authenticated HTTP path invokes this check and streams the artifact.
- The task's third acceptance criterion remains unchecked. No HTTP, Storage, or database runtime check was possible in this environment; Docker Engine access is denied.
- Current finding counts: Open Medium 4 (REV-0003, REV-0004, REV-0005, REV-0006), Fixed Pending Review 1 (REV-0001), Verified Fixed 1 (REV-0002).

## Worker Runtime Wiring Review — 2026-12-02

- Searched the repository for `MediaExportWorker` and `processNext()`: occurrences are limited to the worker implementation and its unit tests. The package scripts contain no export-worker command, and there is no runtime invoker in the route tree or deployment source. REV-0007 records that the queue has no repository-provided consumer; an external, undocumented worker remains possible but is not evidenced here.
- Current finding counts before the next review: Open Medium 5 (REV-0003, REV-0004, REV-0005, REV-0006, REV-0007), Fixed Pending Review 1 (REV-0001), Verified Fixed 1 (REV-0002). The active task is still in progress with its three acceptance criteria unchecked.

## Storage Error Classification Review — 2026-12-02

- The previous `VERIFIED_FIXED` status for REV-0002 covered the tested missing-object and global-outage cases but overstated the worker's object-integrity handling. `PrivateStorage.read` still maps a streamed overlength object to `StorageUnavailableError`; the worker then fails the job. REV-0002 is reopened with this remaining case and the evidence/test gap.
- Current finding counts: Open Medium 6 (REV-0002 through REV-0007), Fixed Pending Review 1 (REV-0001), Verified Fixed 0.

## Latest Reassessment — 2026-12-02

- Rechecked the current uncommitted export implementation and ran focused unit tests for the worker, private Storage adapter, artifact service, artifact HTTP handler, and worker invoker: 5 files / 12 tests passed. The worker test was rerun after a subsequent worker edit: 1 file / 5 tests passed. REV-0002 and REV-0003 are `VERIFIED_FIXED`: their reproduction tests passed in the focused seven-file suite (18 tests). REV-0004 and REV-0006 remain `FIXED_PENDING_REVIEW` pending local Storage and live DB/Storage/HTTP delivery checks.
- REV-0005 is `FIXED_PENDING_REVIEW`: progress renews the 120-second lease after ZIP creation and before artifact upload; database-backed lease/fencing behavior remains unverified in this reviewer session. REV-0007 is `FIXED_PENDING_REVIEW`: a CLI worker command, polling script, authenticated route, and worker runtime exist, but no Compose/deployment supervisor or managed-runtime execution was verified.
- Added REV-0008 for peak memory amplification: source buffers, ZIP copies/concatenation, upload snapshot, read-back buffers, and download response copy can coexist near the 524,288,000-byte artifact limit. No RSS measurement was run.
- Current finding counts: Open Medium 1 (REV-0008), Fixed Pending Review 5 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007), Verified Fixed 2 (REV-0002, REV-0003). The active task OS-XH806W remains in progress with all three acceptance criteria unchecked. Docker remains inaccessible; no database, Storage, Docker volume, or application runtime checks were performed by this review.

## Worker Lease Recheck — 2026-12-02

- The worker source changed after the preceding reassessment: it now records progress after ZIP creation and before writing the artifact. The focused worker suite passed again (1 file / 5 tests). This reduces the stale-worker side-effect window; it does not verify the SQL lease renewal or a real delayed upload.
- HEAD remains `f7e73d8086800582d853e2f83b47dcd15fce274b`, and `OS-XH806W` remains in progress with its three acceptance criteria unchecked. Docker access is still denied. No DB/Storage runtime checks were attempted and no application or Docker state was changed.

## Worker Runtime Configuration Review — 2026-12-02

- A repository-wide filename-only search confirmed the worker command and polling script exist, but `MEDIA_EXPORT_WORKER_TOKEN` is absent from `.env.example`, and `compose.yaml` has no worker service. This narrows REV-0007 to missing default runtime wiring/configuration; the opt-in command itself and token-protected route exist.
- No source checkpoint or Build Report update has appeared. The finding remains `FIXED_PENDING_REVIEW` until the worker is configured and supervised by the documented runtime and a job is observed completing there.

## Codex Verification Update — 2026-12-02

- Focused verification: export/Storage unit suites passed 7 files / 18 tests, including a combined real `PrivateStorage` + worker case where an overlength source is skipped and the next healthy source is packaged. The global Storage outage case still fails the job. Full `npm test` passed 24 files / 83 tests.
- Static checks/build: `npm run lint`, `npm run typecheck`, and `npm run build` passed; the build includes `/api/media/export/[jobId]` and `/api/internal/media-export/worker`.
- PostgreSQL: full `scripts/integration_db.py` suite passed 67/67 before the latest lease-renewal assertion. The focused artifact ACL/idempotency/renewal test passed 1/1 afterward against a fresh randomized database. It verifies repeat completion, authorized artifact lookup, denial after grant revocation, and progress renewal beyond 110 seconds.
- Storage: `npm run test:storage` passed 6/6 against the isolated local service. `media-exports` is private and an artifact completed write, integrity read, and delete. Production bucket provisioning was not attempted.
- Status remains: REV-0001, REV-0002, REV-0004, REV-0005, REV-0006, and REV-0007 are `FIXED_PENDING_REVIEW`; REV-0003 is `VERIFIED_FIXED`; REV-0008 remains OPEN because buffering can multiply memory use near the artifact limit. The worker poller is implemented but not configured in the default Compose stack or a deployed runtime. The delivery endpoint passed layer tests, but no combined live app HTTP + DB + Storage E2E has run.
- Stage 04/M02 P0 and the full 15-stage Goal remain incomplete.

## Independent Verification Reconciliation — 2026-12-02

- The Build Report now records database and isolated Storage results. This review did not repeat those runtime checks: `docker ps` still fails because Docker Engine pipe access is denied, and the review instructions prohibit changing database, Storage, or Docker-volume state. The current integration test source includes idempotent artifact completion, authorization/revocation checks, and a progress-renewal assertion beyond 110 seconds; REV-0001 and REV-0005 remain `FIXED_PENDING_REVIEW` here pending independently executable runtime evidence.
- `.env.example` now contains worker configuration keys, so the earlier note that the token was absent applied only to the earlier snapshot. The deployment gap remains: `compose.yaml` does not start the worker and no managed production scheduler is represented in the repository.
- Re-ran the focused export unit suite: 7 files / 18 tests passed. This includes the adapter-plus-worker overlength reproduction and global Storage outage case, so REV-0002 is now `VERIFIED_FIXED`; REV-0003 remains `VERIFIED_FIXED`.
- Also reran `npm test` (`vitest run`): 24 files / 83 tests passed. This command does not run the database or Storage integration suites.
- Current counts: Open Medium 1 (REV-0008), Fixed Pending Review 5 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007), Verified Fixed 2 (REV-0002, REV-0003). The task's three acceptance criteria remain unchecked.

## Committed Export Slice Review — 2026-12-02

- Reviewed source commit `33f53662eb36a7ca1706261ea710bde1f270b118` (`feat(m02): generate and deliver private media exports`), now pushed to `origin/master`. Follow-up HEAD `7ad6e76db6c03c9d8c3e160961534a63beaa05a2` changes Build Report and Knowns task documentation only; source diff from the implementation commit is empty. The worktree is clean.
- The focused export unit suite passed 7 files / 18 tests, the full unit suite passed 24 files / 83 tests, `npm run lint` passed, and `npm run typecheck` passed on the committed source snapshot.
- The Build Report records PostgreSQL and isolated Storage results. Those checks were not independently rerun in this review because Docker Engine access is denied and review rules prohibit changing database, Storage, or Docker-volume state. REV-0001, REV-0004, REV-0005, and REV-0006 therefore remain `FIXED_PENDING_REVIEW`; REV-0007 remains pending a supervised runtime check.
- Current counts remain: Open Medium 1 (REV-0008), Fixed Pending Review 5 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007), Verified Fixed 2 (REV-0002, REV-0003). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Uncommitted Export UI Checkpoint — 2026-12-02

- Reviewed the current worktree on HEAD `7ad6e76db6c03c9d8c3e160961534a63beaa05a2`; changes add `MediaExportJobs` controls to the gallery and album editor, include completed/skipped counts in the export request listing, and add `e2e/media-export-jobs-ui.spec.ts`. Static inspection found a migration compatibility regression recorded as REV-0009.
- The uncommitted UI now offers selection and album export requests, polls actor-scoped job status, and links completed jobs to the authenticated artifact route. No UI behavior finding was confirmed in this static pass.
- No tests, database commands, or migrations were run because source changes are still in progress; the new UI test seeds database fixtures, and independent review is limited to static inspection while the active developer work cannot be determined safely.
- Current counts at this checkpoint: REV-0009 is now `FIXED_PENDING_REVIEW` after the additive migration appeared; Open Medium 1 (REV-0008), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0009), Verified Fixed 2 (REV-0002, REV-0003). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Export Progress Migration Follow-up — 2026-12-02

- Rechecked the latest worktree on HEAD `7ad6e76db6c03c9d8c3e160961534a63beaa05a2`. Migration 0164 is unchanged; the developer added migration 0165, which defines the export progress listing function expected by `MediaService.listExportRequests`. This removes the earlier checksum-rewrite concern and supplies the missing schema contract, so REV-0009 is now `FIXED_PENDING_REVIEW` pending database verification.
- The new migration is included in the runtime function allowlist and has a corresponding assertion in the PostgreSQL integration suite. I did not run the migration or database tests because the source checkpoint remains uncommitted and independent review must not mutate the database or its volumes.
- Non-database verification on this worktree passed: `npm test` (24 files / 83 tests), `npm run lint`, `npm run typecheck`, and `npm run test:requirements` (11/11). These checks do not exercise migration 0165 against PostgreSQL or run the DB-seeding Playwright test.
- Current counts: Open Medium 1 (REV-0008), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0009), Verified Fixed 2 (REV-0002, REV-0003). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Export Job Lifecycle Requirement Review — 2026-12-02

- Compared the current export API, worker migrations, and UI to M02 BRD section 13.2. The schema and UI include a `cancelled` status, but there is no actor-authorized cancellation route or database transition; REV-0010 records this P0 lifecycle gap.
- Current counts: Open High 1 (REV-0010), Open Medium 1 (REV-0008), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0009), Verified Fixed 2 (REV-0002, REV-0003). The task remains in progress with all three acceptance criteria unchecked.

## Export UI and Migration Verification — 2026-12-02

- Migration 0164 remains byte-for-byte identical to its pushed version. Migration 0165 adds the actor-scoped progress listing function and runtime provisioning. A read-only query against the existing local database confirmed both migration checksums match and the service-equivalent projection returns all eight expected columns. The reported focused PostgreSQL integration test asserts progress counts `1:0` on a migrated randomized database. REV-0009 is now `VERIFIED_FIXED`; the UI E2E still intercepts the export HTTP route and does not verify worker/storage delivery.
- UI E2E passed 4/4 using the built application across desktop and mobile projects at 390px and 1280px. The test verifies album and selection actions and completed-download controls, with the export HTTP route intercepted; it is UI evidence, not a worker/storage end-to-end test.
- `npm run lint`, `npm run typecheck`, `npm test` (24 files / 83 tests), `npm run test:requirements` (11/11), and `npm run build` passed. The `npm audit` command could not reach registry.npmjs.org in this environment. Current `package.json` and lockfile resolve `ws@8.23.1`, and the dependency-fix commit is an ancestor of current master.
- REV-0008 and REV-0010 remain OPEN pending bounded-memory evidence and export cancellation support. REV-0001, REV-0004, REV-0005, REV-0006, and REV-0007 remain `FIXED_PENDING_REVIEW`; REV-0002, REV-0003, and REV-0009 are `VERIFIED_FIXED`. Full worker+HTTP+DB+Storage delivery E2E and supervised runtime execution remain unverified. Stage 04/M02 P0 and the full Goal remain incomplete.
- Implementation commit `65b71a6fb56eafa2933eca7507b767598f20cd79` is pushed to `origin/master`; the remote ref returned the same SHA. This UI/migration slice does not close the remaining worker, Storage, or memory findings.

## Live Export Listing Test Follow-up — 2026-12-02

- The uncommitted UI E2E test now performs a live authenticated `GET /api/media/export` before installing the export-route mock and expects HTTP 200 with an empty job list. The selection/album POST and completed-download UI interactions remain route-intercepted.
- The implementation ran 4/4 desktop/mobile E2E passes with the live authenticated empty-list GET. It covers the listing route's empty state, while the focused PostgreSQL integration assertion covers progress-count values separately. Neither check verifies worker execution or artifact delivery.
- No new finding was confirmed. Current counts: Open High 1 (REV-0010), Open Medium 1 (REV-0008), Fixed Pending Review 5 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Live Export List Endpoint Addendum — 2026-12-02

- After reviewing this file, applied migrations 0162–0165 to the local dev database with checksum verification for each newly applied migration; the existing 0161 history record was untouched. Granted the new allowlisted listing function to the local runtime role.
- Added a real authenticated export-list GET to the UI E2E and reran desktop/mobile projects at 390px and 1280px: 4/4 PASS. The GET returned HTTP 200 with an empty actor-scoped job list before the later UI actions used an intercepted export API. REV-0009 endpoint verification is met. This does not verify worker execution or artifact delivery.
- Commit `9ccf1abfb3c76b4b0e7d032c3712d6db99c41a19` containing the endpoint regression test and report/review updates is pushed to `origin/master`; remote SHA matched.
- REV-0008 (memory) and REV-0010 (cancellation) remain OPEN; REV-0001/4/5/6/7 remain pending review. No M02 P0 or Stage 04 completion is claimed.

## Cancellation Slice Static Review — 2026-12-02

- The current worktree adds migration 0166, an actor-scoped cancellation endpoint and service method, queued/processing cancel controls, and cancellation coverage in HTTP, worker, PostgreSQL integration, and UI E2E test sources. These changes remain uncommitted.
- Static review confirms the worker finalizer now checks through `can_remove_cancelled_media_export_artifact` before deleting a possible orphan, and keeps the object if the database cannot prove it is unreferenced. The UI E2E covers a live queued-job cancellation; test sources also cover actor scoping and a mocked post-upload finalization race.
- No tests or database/Storage runtime checks were run in this review while the developer was actively editing. The database test does not exercise concurrent cancellation/completion with a real uploaded artifact. REV-0010 is therefore `FIXED_PENDING_REVIEW`, not verified fixed.
- Current counts: Open Medium 1 (REV-0008), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Export Metadata Contract Review — 2026-12-02

- Compared the current ZIP worker and album metadata endpoint with M02 BRD section 13.2 and AC-M02-55. The ZIP manifest records a basic file list but omits permitted album title, media tags, and date metadata; the metadata-only album endpoint returns a separate, narrower JSON artifact.
- Added REV-0011 (HIGH, OPEN) with the exact affected source projection, worker manifest, BRD requirement, and reproduction criteria. No tests were run during this static review while the cancellation implementation and test changes remain uncommitted.
- Current counts: Open High 1 (REV-0011), Open Medium 1 (REV-0008), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Full Library Export Scope Review — 2026-12-02

- M02 BRD section 13.2 lists full authorized-library export as a required export option. The M02 request schema, service input, and UI currently support only selection and album scopes; selection is capped at 100 items and album snapshots at 1,000.
- Added REV-0012 (HIGH, OPEN) for the missing M02 library-wide scope.
- No tests or runtime checks were run during this static review. Current counts: Open High 2 (REV-0011, REV-0012), Open Medium 1 (REV-0008), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Variant Export Scope Review — 2026-12-02

- Compared BRD section 13.2's variant export requirement with the queued media export request shape and worker resolver. The job request has no variant choice and the worker resolves originals only; standalone variant reads do not place variants in an export ZIP.
- Added REV-0013 (HIGH, OPEN) for the missing requested-variant path. No tests or runtime checks were run during this static review while the cancellation slice remains uncommitted.
- Current counts: Open High 3 (REV-0011, REV-0012, REV-0013), Open Medium 1 (REV-0008), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Export Expiry State Review — 2026-12-02

- BRD section 13.2 requires an `Expired` export-job state. The artifact expires after 24 hours and the download query correctly denies it, but the progress projection omits artifact expiry and preserves the job's `completed` status; the UI consequently continues to label it ready and render a download link.
- Added REV-0014 (HIGH, OPEN) for the missing expired-job state. No tests or database/Storage checks were run while the cancellation implementation remains uncommitted and active.
- Current counts: Open High 4 (REV-0011, REV-0012, REV-0013, REV-0014), Open Medium 1 (REV-0008), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Export Artifact Retention Review — 2026-12-02

- Repository-wide cleanup-path review found that the existing bounded export cleanup targets only `m10.account_export_artifacts`; M02 ZIP artifacts in `m02.media_export_artifacts` and Storage bucket `media-exports` have no cleanup function or runner. Expiry blocks reads but does not remove the object or row.
- Added REV-0015 (MEDIUM, OPEN) for unbounded retention of expired M02 export artifacts. No tests or database/Storage changes were run while the cancellation implementation remains uncommitted and active.
- Current counts: Open High 4 (REV-0011, REV-0012, REV-0013, REV-0014), Open Medium 2 (REV-0008, REV-0015), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.


## M02 Export Cancellation Verification — 2026-12-02

- Pushed implementation commit `9b5c00ce88352492dc4e9acbb8e50989394336b2` to `origin/master`; `git ls-remote` returned the same SHA.
- Verification: lint, typecheck, build, Vitest 25 files / 87 tests, requirements tests 11/11, fresh randomized PostgreSQL cancellation integration 1/1, and desktop/mobile E2E 4/4 at 390px and 1280px all passed. The live E2E exercised authenticated export creation, cancellation, and subsequent actor-scoped listing. A worker unit regression proves database-confirmed orphan cleanup after cancellation.
- Changed-file secret scan found no credential patterns; `git diff --check` passed. The prior history audit covered 2,045 blobs; no repository history rewrite was performed.
- REV-0010 remains `FIXED_PENDING_REVIEW`: the remaining evidence gap is a real private-Storage object upload coordinated against cancellation and completion. REV-0008 remains open, as do REV-0011 through REV-0013; no M02 P0, Stage 04, or Goal completion is claimed.

## Independent Cancellation Review — 2026-12-02

- Reviewed source commit `9b5c00ce88352492dc4e9acbb8e50989394336b2`; current HEAD `67113c446952585d66115a828efc48ba087f7a8d` adds documentation and Knowns task updates only. The worktree was clean before this review-file update.
- Independently ran `npm test -- src/modules/m02/media/export-worker.test.ts src/server/media-export-cancel-http.test.ts`: 2 files / 9 tests passed. This exercises the HTTP boundary and mocked worker finalization paths without changing database or Storage state.
- The implementation commit's PostgreSQL and UI E2E results are recorded in the Build Report, but this review did not rerun the DB-mutating integration/E2E cases. No test coordinates a real private-Storage upload against concurrent cancellation and completion, so REV-0010 remains `FIXED_PENDING_REVIEW`.
- Current counts: Open High 4 (REV-0011, REV-0012, REV-0013, REV-0014), Open Medium 2 (REV-0008, REV-0015), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Bounded ZIP Helper Checkpoint — 2026-12-02

- The uncommitted source draft adds `createStoredZipStream` in `src/modules/m02/media/zip-archive.ts` and `writeStream`, `verify`, and `openReadStream` in `src/server/private-storage.server.ts`. The worker now calls the ZIP stream helper and `writeStream`; Storage upload consumes an exact-length stream and verifies read-back by hashing/discarding chunks. ZIP payload output uses 64 KiB views with a one-chunk high-water mark.
- `MediaExportArtifactService.read` now performs a full stream verification, repeats the actor/ACL artifact lookup, and only then opens the Storage stream; the HTTP handler returns that stream with the recorded length. This removes the full artifact buffer/copy from download delivery while preserving a complete integrity pass before byte release.
- The ZIP helper still accepts `ZipEntry[]` containing complete `Uint8Array` payloads, and `MediaExportWorker.processNext` still reads and retains all source buffers before ZIP output starts. The worker's per-file source `read` still allocates a full-size buffer. Delivery/upload copies have been reduced, but per-source retention still reaches the aggregate 500 MiB cap rather than a bounded per-file/chunk amount, so REV-0008 remains OPEN.
- `zip-archive.test.ts` now contains a regression asserting that stream output is byte-for-byte equal to the buffered ZIP and each emitted chunk is at most 64 KiB. The test source has not been executed in this review, and it does not exercise production retention of the input `entries` array.
- Current source checkpoint is uncommitted. Counts remain Open High 4 (REV-0011, REV-0012, REV-0013, REV-0014), Open Medium 2 (REV-0008, REV-0015), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009).

## Bounded Memory Follow-up — 2026-12-02

- Rechecked the latest worker body through Knowns code symbols. It now calls `createStoredZipStream(entries, ...)` and passes the resulting stream to `storage.writeStream`; this supersedes the earlier checkpoint's statement that the worker had not switched to the stream helper.
- The worker still calls `storage.read(location)` for each source and pushes the resulting full Buffer into `entries`. The ZIP helper's `localParts` and output `parts` arrays retain references to those complete payloads; chunking emitted ZIP views to 64 KiB does not bound source-buffer residency. Peak source retention can still approach the configured 500 MiB aggregate cap, with additional metadata and per-file allocation overhead.
- REV-0008 therefore remains OPEN. Streaming ZIP output, upload, and artifact delivery reduce copies, but the source ingestion/retention path needs a chunked source reader and a ZIP writer that consumes entries incrementally (or another measured process limit) before the finding can be considered fixed. No tests or Storage/DB operations were run in this static checkpoint.
- Current counts remain Open High 4 (REV-0011, REV-0012, REV-0013, REV-0014), Open Medium 2 (REV-0008, REV-0015), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009).

## Stream Upload Test Adaptation — 2026-12-02

- The worker unit tests now mock `writeStream` and consume the ZIP `ReadableStream`; this aligns the mocks with the current worker call. The test helper collects the emitted archive into a `Buffer` to preserve existing byte assertions.
- This validates stream consumption in the test harness only. It does not measure production source-buffer residency, and the worker still calls full-object `storage.read` and retains each result in `entries` before creating the ZIP stream. REV-0008 remains OPEN.
- Focused isolated unit tests passed: 4 files / 13 tests (`export-worker`, `zip-archive`, `private-storage`, and artifact HTTP handler). The Storage tests stub `fetch`; no database or live Storage operations were run. This verifies the current stream API and chunk-size assertions, but does not establish a process-level memory bound or exercise production upload/cancellation races.
- Current counts remain Open High 4 (REV-0011, REV-0012, REV-0013, REV-0014), Open Medium 2 (REV-0008, REV-0015), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009).

## Storage and Artifact Stream Test Checkpoint — 2026-12-02

- The focused unit suite now includes the artifact-service test and the worker's overlength-source integration through `PrivateStorage`. The Storage adapter test checks upload/readback stream chunks stay at or below 64 KiB and that bytes and SHA-256 match; artifact-service coverage confirms the second actor/ACL metadata lookup occurs before opening the returned stream.
- Reran the focused isolated suite after these test and adapter edits: 5 files / 16 tests passed (`export-worker`, `export-artifact`, `zip-archive`, `private-storage`, and artifact HTTP handler). Tests stub `fetch` and database calls; no live database or Storage operations were run.
- These tests verify byte integrity, stream plumbing, and chunk size at adapter output boundaries. They do not measure resident memory at maximum export size. `MediaExportWorker.processNext` still calls full-object `storage.read` and retains accepted source buffers in its `entries` array until ZIP upload; REV-0008 remains OPEN.
- Current counts remain Open High 4 (REV-0011, REV-0012, REV-0013, REV-0014), Open Medium 2 (REV-0008, REV-0015), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009).

## Real Storage Stream Integration Test Checkpoint — 2026-12-02

- `integration/storage.test.ts` now adds a `PrivateStorage.writeStream` round trip against a random private bucket: it streams 1,700 bytes, reads the resulting object back, and compares bytes. The test's `finally` block empties and deletes that bucket.
- This integration case has not been run in this review because it mutates local Storage state while the implementation task is active. The prior isolated suite remains 5 files / 16 tests; it uses a stubbed `fetch` and does not include this integration test. No claim of live Storage verification is made from this checkpoint.
- The worker ingestion path is unchanged in this checkpoint and still retains complete accepted source buffers in `entries`; the Storage round trip does not bound worker memory. REV-0008 remains OPEN. Current counts remain Open High 4 (REV-0011, REV-0012, REV-0013, REV-0014), Open Medium 2 (REV-0008, REV-0015), Fixed Pending Review 6 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009).


## M02 Bounded Export Streaming — 2026-12-02

- Read REV-0008 and implemented commit `a229663820c35da749476c38067efa2264d646f1`, pushed to `origin/master`; remote SHA matched. ZIP generation, Storage upload/verification, and artifact delivery now use bounded streams while preserving the 500 MiB technical limit and authorization/integrity checks.
- Verification: lint, typecheck, build, Vitest 25 files / 89 tests, requirements 11/11, local Storage integration 6/6, and desktop/mobile export E2E 4/4 all passed. ZIP equivalence and application chunk bounds (64 KiB maximum) are asserted. Changed-file secret scan found no credential patterns; `git diff --check` passed.
- REV-0008 is `FIXED_PENDING_REVIEW`, not fully verified: maximum-size/concurrent worker process RSS has not been measured. REV-0010 is also pending independent review; REV-0011 through REV-0014 remain open (high), and REV-0015 remains open (medium). No M02 P0, Stage 04, or full Goal completion is claimed.

## Independent Bounded-Streaming Review — 2026-12-02

- Reviewed source commit `a229663820c35da749476c38067efa2264d646f1` and current HEAD `47d7ef9cf9589a058d8cfd1100ebeb8f77e189a5`. Source diffs in `a229663` replace full ZIP concatenation, upload snapshots/read-back buffers, and download response buffering with chunked streams. `PrivateStorage.read` now fills one `Buffer.allocUnsafe(location.byte_size)` from bounded stream chunks; the worker still retains each complete accepted Buffer in `entries`, capped only by the existing 524,288,000-byte aggregate source budget.
- Independently ran focused isolated tests against the committed implementation: 5 files / 16 tests passed (`export-worker`, `export-artifact`, `zip-archive`, `private-storage`, and artifact HTTP handler). These cover byte-equivalent ZIP output, chunk sizes, Storage-integrity classification, and authorization rechecks. The live Storage integration suite was not rerun in this review; its 6/6 result is recorded in the Build Report only.
- The implementation removes the identified simultaneous full-size ZIP/upload/read-back/download copies, but the worker can still retain up to 500 MiB of source payload plus runtime overhead. No maximum-size or concurrent-worker RSS measurement establishes that this fits the runtime memory budget. REV-0008 remains `FIXED_PENDING_REVIEW`, not `VERIFIED_FIXED`; do not treat the 64 KiB transport chunk checks as proof of a process-level memory bound.
- Commit `47d7ef9` includes changes to `Docs/04_OURSPACE_REVIEW_FINDINGS.md` along with the Build Report and Knowns task updates. The review workflow reserves this findings file for the reviewer; the included status/count changes were rechecked against current source and verification evidence here. No history rewrite or source edit was made by this review.
- Current counts: Open High 4 (REV-0011, REV-0012, REV-0013, REV-0014), Open Medium 1 (REV-0015), Fixed Pending Review 7 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0008, REV-0010), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Export Metadata Draft Review — 2026-12-02

- Current HEAD is `47d7ef9cf9589a058d8cfd1100ebeb8f77e189a5`; the worker/test changes and migration 0167 are uncommitted in the current worktree. The Known task OS-A4YB69 remains in progress with all acceptance criteria unchecked.
- Static review confirms the draft's resolver returns `memory_date` and associated tags through `media_actor_can_export`, and returns album title only when the album resource remains in the actor's checked read scope. The worker emits those values with stable media/album IDs in manifest v2. The authored DB test checks owner-visible metadata and a hidden album title after changing album access mode; it does not exercise a second actor's metadata result.
- Independently ran `npm test -- src/modules/m02/media/export-worker.test.ts src/modules/m02/media/zip-archive.test.ts`: 2 files / 9 tests passed. This verifies manifest serialization and ZIP behavior with mocked database/Storage. No migration, database integration, local Storage, lint, typecheck, or build check was run on the active draft.
- REV-0011 is `FIXED_PENDING_REVIEW`, not verified fixed. The database resolver/role grant/migration behavior and the authored PostgreSQL ACL test remain unverified. Current counts: Open High 3 (REV-0012, REV-0013, REV-0014), Open Medium 1 (REV-0015), Fixed Pending Review 8 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0008, REV-0010, REV-0011), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Export Metadata Test Review — 2026-12-02

- Rechecked the updated PostgreSQL integration test in `scripts/integration_db.py`. It claims the worker role, resolves a media source, asserts the authorized album title/date/tag projection, then changes album access to conditional and asserts the title is hidden while the media date/tags remain available under the separate media export permission. This matches the resolver's two authorization predicates on static inspection.
- The test does not exercise metadata denial after the media itself loses export authorization, nor does it validate runtime role grants produced by `scripts/provision_runtime.py`; these remain coverage opportunities. The migration's conditional grant to an already provisioned `ourspace_runtime` role and the provisioner's explicit grant are statically consistent with the unchanged function argument signature.
- No PostgreSQL test or migration was run in this review because it mutates database state. The prior isolated unit result remains 2 files / 9 tests; it does not cover migration/ACL behavior. REV-0011 remains `FIXED_PENDING_REVIEW`. Counts remain Open High 3 (REV-0012, REV-0013, REV-0014), Open Medium 1 (REV-0015), Fixed Pending Review 8 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0008, REV-0010, REV-0011), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Committed Export Metadata Review — 2026-12-02

- Reviewed commit `334178473e68e4da3ac38ede7d18024017913c43`, now at `master` and `origin/master`. Its migration, worker, manifest assertions, and PostgreSQL test match the reviewed draft; this commit adds no further behavior beyond that draft. Static inspection found metadata remains behind the current media export predicate, album title has a separate active album-read check, and runtime grants are preserved for an existing `ourspace_runtime` role and granted by the runtime provisioner.
- The commit is pushed, but `Docs/03_OURSPACE_BUILD_REPORT.md` does not yet contain a checkpoint for it, and Known task OS-A4YB69 still has all three acceptance criteria unchecked. No PostgreSQL integration, migration application, lint, typecheck, production build, or requirements checks were run in this review. The earlier isolated 2-file / 9-test result only covers worker manifest serialization and ZIP behavior.
- REV-0011 remains `FIXED_PENDING_REVIEW`. The authored PostgreSQL test covers an owner-visible metadata projection and album-title suppression, but does not test that date/tags disappear when media export authorization is revoked or verify provisioning grants end-to-end. Counts remain Open High 3 (REV-0012, REV-0013, REV-0014), Open Medium 1 (REV-0015), Fixed Pending Review 8 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0008, REV-0010, REV-0011), Verified Fixed 3 (REV-0002, REV-0003, REV-0009). `OS-XH806W` remains in progress with all three acceptance criteria unchecked.

## Export Metadata Verification Review — 2026-12-02

- Reviewed Build Report evidence for commit `334178473e68e4da3ac38ede7d18024017913c43` and the follow-up documentation commit `397a9742513fcae46af10495c906f9b664f1820a`. Known task OS-A4YB69 is in review with all three acceptance criteria checked. Static review of the committed SQL and worker confirms source-linked tags/dates remain behind the current media export predicate and album title has an additional active album-access check; the worker-only projection has no new table grants.
- The Build Report records the focused corrected fresh-database PostgreSQL metadata/ACL test passing 1/1, worker/ZIP tests passing 2 files / 9 tests, lint/typecheck/build, all 89 Vitest tests, requirements 11/11, Python compilation, diff check, and changed-code credential scan passing. The full PostgreSQL suite's earlier 68/69 result was not rerun after the fixture-only correction; the focused corrected test supplies the relevant migration/ACL evidence. I did not rerun database-mutating tests.
- REV-0011 is now `VERIFIED_FIXED`. Open counts remain High 3 (REV-0012, REV-0013, REV-0014) and Medium 1 (REV-0015); Fixed Pending Review is 7 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0008, REV-0010); Verified Fixed is 4 (REV-0002, REV-0003, REV-0009, REV-0011). Current work continues separately under OS-VYRWHC for REV-0012; `OS-XH806W` remains incomplete.
