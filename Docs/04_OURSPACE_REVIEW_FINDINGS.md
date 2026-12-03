# OUR SPACE — INDEPENDENT REVIEW FINDINGS

## Review Overview

- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee` (`docs(m01): record library implementation verification`; M01 create/list/open UI implementation is in parent `36b5db4410f5e8c6f38ef4e34716d9caff668b4e`)
- Last review timestamp: 2026-12-03 13:34 (Asia/Saigon)
- Current stage: Stage 05 — M01 Photobook; M02 export reconciliation continues
- Overall assessment: One high and five medium findings remain open; eight are fixed pending independent reproduction, and six are verified fixed. M02 full-library and requested-variant export are verified against current-HEAD CI regressions; the cross-layer expiry path and cleanup deployment remain pending. M01 has unapproved client-side text-length restrictions, missing whitespace-title feedback, a Published Reader authorization gap, and no CI execution of its two-account Photobook E2E; M02 library-part failure handling can leave an untracked private ZIP object. M01 P0 and the full project remain incomplete.
- Open Critical: 0
- Open High: 1
- Open Medium: 5
- Open Low: 0
- Fixed Pending Review: 8
- Verified Fixed: 6

## Findings

### REV-0001 — Ambiguous finalization response can delete a completed export artifact

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: AC-M02-54, AC-M02-56
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `db/migrations/0164_m02_media_export_artifacts.sql`
- Evidence: The former unconditional cleanup in `export-worker.server.ts:146-151` has been replaced by `finalizeMediaExport` at lines 133-161. The current migration `0164_m02_media_export_artifacts.sql:111-117` returns true for a repeated completion only when the completed job's bucket, object key, size, hash, media IDs, and expiry match. The worker computes expiry once before retrying (`export-worker.server.ts:132`), and both unit tests model the repeated completion as true. `scripts/integration_db.py:2767-2770` now calls the SQL completion function twice with identical arguments and asserts both results are true.
- Actual behavior: The initial implementation could delete an artifact after completion committed but its response was lost. The SQL migration now makes an exact repeated completion idempotent, and the worker unit test simulates a committed completion followed by a lost response and preserves the uploaded object. The full PostgreSQL regression separately completes the exact artifact twice and verifies it remains readable. However, no worker/database integration combines the lost-response condition with the real SQL function, as required by the verification criteria.
- Expected behavior: An ambiguous completion result must not delete an object that may already be referenced by a committed completed job. Reconcile the job/artifact state or use an idempotent finalization and cleanup protocol before removal.
- Reproduction steps: Run `MigrationIntegrationTests.test_m02_media_export_artifact_acl_at_completion_and_delivery` against a fresh disposable PostgreSQL database. It completes the same artifact twice, then verifies authorized read succeeds and read after grant revocation returns no row. A separate worker test should simulate response loss and exercise the migration's exact idempotent completion behavior.
- Impact: The code and separate worker/SQL regressions cover both halves of the fix, but the combined lost-response database path remains unverified.
- Recommended fix: Keep cleanup fenced and idempotent completion tied to an exact artifact match; add and run a worker/database integration case that commits completion, loses the response, retries the exact arguments, and confirms the artifact remains readable.
- Verification criteria: The focused database test passes on migration 0164, and a worker/database test simulates a commit with a lost response, confirms the retry matches the completed artifact, and verifies the referenced object remains readable.
- First detected commit: Worktree based on `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe` (finding is in uncommitted changes)
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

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
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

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
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

### REV-0006 — Artifact delivery lacks full execution-time ACL E2E verification

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 3 (current ACL check before artifact download)
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/app/api/media/export/[jobId]/route.ts`, `src/server/media-export-artifact-http.server.ts`, `src/server/media-export-artifact-runtime.server.ts`, `src/modules/m02/media/export-artifact.server.ts`, `db/migrations/0164_m02_media_export_artifacts.sql`
- Evidence: A job-specific `GET /api/media/export/[jobId]` route calls `mediaExportArtifactRuntime`. Its HTTP handler authenticates same-origin requests and returns private no-store bytes; `MediaExportArtifactService` calls `read_media_export_artifact`, reads Storage, then rechecks SQL authorization and artifact metadata before returning bytes. The Build Report records `npm run test:m02:artifact-live` passing 1 file / 3 tests with live PostgreSQL, private Storage, the real worker, two accounts/sessions, and authenticated artifact HTTP; the revocation-during-Storage-verification case returned no artifact bytes. Mocked HTTP/service tests also cover cross-site and unauthenticated requests. This review did not rerun the DB/Storage integration.
- Actual behavior: The authenticated delivery path and second ACL check are now implemented. The live DB/Storage/HTTP path and revocation check are reported passing; independent reproduction remains pending.
- Expected behavior: An authenticated download request must recheck the requesting actor's current permissions at delivery time and release artifact bytes only after that check succeeds.
- Reproduction steps: Queue and complete an export, then verify authenticated owner and grantee downloads against the live database and Storage. Revoke access during artifact Storage I/O and confirm the response returns no artifact bytes; cover expired, invalid, and unauthenticated requests.
- Impact: The download route and layer tests exist, but the reported live test covers the revocation-during-read acceptance, pending independent reproduction.
- Recommended fix: Independently rerun the focused live artifact delivery/revocation check when an isolated local test window is available.
- Verification criteria: An owner and authorized grantee can download a completed artifact; after relevant media or album permission is revoked, the request returns no artifact bytes; invalid, expired, unauthenticated, and cross-origin requests are rejected.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

### REV-0007 — Export worker runner is not wired into a managed runtime

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 1 (durable worker claims)
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `src/server/media-export-worker-runtime.server.ts`, `src/server/media-export-worker-http.server.ts`, `src/app/api/internal/media-export/worker/route.ts`, `scripts/media_export_worker.py`, `package.json`, `.env.example`, `compose.yaml`
- Evidence: `compose.yaml` now defines a local worker service using `scripts/media_export_worker.py` with restart supervision; `package.json` also retains the standalone `worker:media-export` command. The Build Report records a supervised local worker check. No production scheduler or managed worker deployment is present in the checked-in runtime config, and no production execution was verified.
- Actual behavior: The checked-in local Compose runtime now starts and restarts the worker. Production deployment still needs an independently configured worker/scheduler.
- Expected behavior: The application or deployment must start a durable background worker that polls/claims jobs and continues processing independently of user requests.
- Reproduction steps: Start the documented local Compose runtime and verify it starts/restarts the worker and advances a queued job. Inspect the production deployment configuration for an equivalent supervised process; none is currently checked in.
- Impact: The local development runtime is covered; deployments without an external scheduler or managed worker will leave jobs queued.
- Recommended fix: Configure and verify the worker in the managed production runtime, including secrets, health monitoring, and restart behavior.
- Verification criteria: Start the documented runtime stack, enqueue a job, and verify the configured worker claims and processes it without an ad hoc manual invocation; include a restart/retry test.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

### REV-0008 — Export buffering can multiply peak memory use

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-DXYG05 (child of OS-XH806W)
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 1 (bounded worker processing)
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `src/modules/m02/media/zip-archive.ts`, `src/server/private-storage.server.ts`, `src/server/media-export-artifact-http.server.ts`, `src/modules/m02/media/export-worker.test.ts`, `src/modules/m02/media/zip-archive.test.ts`, `src/server/private-storage.test.ts`, `integration/storage.test.ts`
- Evidence: Commit `a229663820c35da749476c38067efa2264d646f1` replaces worker ZIP concatenation with `createStoredZipStream`, which computes ZIP metadata without copying payload buffers and emits media in chunks no larger than 64 KiB. The worker now validates source objects in a first streaming pass and reopens each checked stream for ZIP output, avoiding retained full-object media buffers. `PrivateStorage.writeStream` sends a known `Content-Length`, hashes the outgoing stream, and verifies Storage read-back by consuming and discarding chunks. `MediaExportArtifactService` verifies bytes and rechecks artifact authorization/expiry before returning a second integrity-checked stream to the HTTP response. Unit tests compare streamed ZIP bytes with the legacy builder and assert 64 KiB maximum chunks for ZIP, upload, and download. The local Storage integration test passed 6/6, including a real streamed upload and read-back. The supported artifact cap remains 524,288,000 bytes.
- Actual behavior: The Build Report records current-source two-pass streaming through selection, album, and library ZIP paths. The 498 MiB single-worker local Storage path measured 128.2 MiB peak RSS (62.4 MiB increase). A later regression ran two 498 MiB workers simultaneously through actual local Storage upload, source reads, ZIP upload/read-back, and artifact delivery; reported peak was 120.6 MiB total (60.7 MiB increase). That test uses a synthetic DB/ACL projection and has not been independently rerun. The local Compose profile defines one worker service with restart behavior but no memory or replica limit, and no production worker concurrency policy is checked in.
- Expected behavior: Enforce resource bounds that reflect peak memory across source reads, archive assembly, upload verification, and download delivery, rather than bounding only the final archive size.
- Reproduction steps: Run `npm test -- --run src/modules/m02/media/zip-archive.test.ts src/modules/m02/media/export-worker.test.ts src/server/private-storage.test.ts src/server/media-export-artifact-http.test.ts src/modules/m02/media/export-artifact.test.ts` and `npm run test:storage`. Both suites pass. The Build Report records the live maximum-size Storage path and a later streaming implementation; independently verify current-source measurements and establish the deployed concurrency policy.
- Impact: The retained full-source-buffer amplification is addressed. Later streaming measurements reduce single-worker live RSS, but concurrent live Storage behavior and the runtime worker-count limit still need validation.
- Recommended fix: Preserve the streaming paths and current authorization/integrity checks. Independently rerun the maximum-size concurrent local Storage measurement, inspect the DB/ACL boundary separately, and establish a supported worker concurrency/memory policy for the target runtime without changing approved product export scope or adding an unapproved quota.
- Verification criteria: Unit and local Storage integration tests prove byte-for-byte ZIP equivalence, <=64 KiB ZIP/Storage chunks, exact Content-Length and hash verification, and streaming response bytes. **Met for deterministic application chunk bounds.** The Build Report records both a maximum-size single-worker and a two-worker live Storage RSS run on the streamed source path; independently rerun and assess those measurements, verify DB authorization separately, and document the managed runtime concurrency/memory limit before closing.
- Remediation status: Knowns task OS-DXYG05 remains in review. Current source no longer retains media payload buffers for ZIP creation, and the report now records a concurrent live Storage benchmark. Independent rerun, authorization/runtime applicability, and a production worker concurrency policy remain outstanding.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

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
- Evidence: M02 BRD section 13.2 names `Cancelled` as an export-job terminal state (line 713). Commit `9b5c00ce88352492dc4e9acbb8e50989394336b2` adds the actor-scoped POST route, cancellation transition, runtime function grants, and UI control. Migration 0166 locks the owner-scoped job row, clears its lease on cancellation, and inserts the command receipt, audit event, and outbox event atomically; completion rejects the cancelled state. The worker's orphan deletion is guarded by the database. The Build Report records `MigrationIntegrationTests.test_m02_media_export_cancellation_is_actor_scoped_and_fenced` plus `integration/media-export-artifact-live.test.ts`'s `fences cancellation against a real artifact upload and completion` (1 file / 3 tests), exercising both cancellation and completion winners with PostgreSQL and loopback private Storage. A separate Storage race suite passed 2/2 with DB outcomes mocked. The live library export test also checks authorized part delivery and denial after grant revocation. These are developer-reported passes; this review has not rerun DB/Storage-mutating reproductions.
- Actual behavior: Current source keeps owner-scoped cancellation and completion behind the migration's row-lock boundary. The reported live integration cancels after actual artifact upload and verifies the job remains cancelled, no artifact row remains, the uploaded object is gone, and source bytes remain; the completion-wins ordering retains the completed artifact and delivers its ZIP bytes. The race behavior is now exercised in the report, but this reviewer has not independently rerun it.
- Expected behavior: Provide a current-actor-authorized cancellation operation for eligible export jobs, with a transactional race boundary against completion so a cancelled job cannot publish or deliver an artifact.
- Reproduction steps: Existing reported runs include the focused cancellation HTTP/worker tests, `MigrationIntegrationTests.test_m02_media_export_cancellation_is_actor_scoped_and_fenced`, `npm run test:m02:artifact-live`, and `npm run test:m02:storage-race`. The live integration coordinates cancellation after upload and before finalization, then exercises the completion-wins ordering and authenticated delivery. The Build Report records 1 file / 3 live integration tests and 2/2 Storage race tests. This review did not rerun them because they mutate local PostgreSQL/Storage state, which the review brief prohibits.
- Impact: Reported tests cover owner authorization, completion fencing, artifact cleanup, source preservation, and both upload/cancel orderings. Independent reproduction of the combined PostgreSQL/Storage integration remains outstanding.
- Recommended fix: Preserve the row-lock boundary and guarded `can_remove_cancelled_media_export_artifact` check. Independently reproduce both orderings with PostgreSQL and private Storage, including authenticated delivery of the completion-wins artifact. Do not let cancellation delete or alter source media.
- Verification criteria: Owner can cancel eligible queued/processing jobs; another actor cannot cancel them; completion-versus-cancel races resolve atomically; cancelled jobs cannot publish, release, or strand artifact bytes; completed jobs and source media remain unchanged. Verify worker cleanup after upload against PostgreSQL and private Storage.
- First detected commit: Worktree based on `7ad6e76db6c03c9d8c3e160961534a63beaa05a2` (finding is in uncommitted changes)
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee` (live DB/Storage race evidence reconciled; independent reproduction remains pending)

### REV-0011 — Media export omits required album and media metadata

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-A4YB69 (child of OS-XH806W)
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; AC-M02-55 (Export metadata)
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md`, `src/modules/m02/media/export-worker.server.ts`, `src/modules/m02/media/export-worker.test.ts`, `src/modules/m02/media/service.server.ts`, `src/app/api/media/export/album-metadata/route.ts`, `db/migrations/0163_m02_media_export_worker_leases.sql`, `db/migrations/0167_m02_media_export_metadata.sql`, `scripts/integration_db.py`
- Evidence: BRD section 13.2 requires a standalone export package with provenance metadata and permitted album, tag, and date information; AC-M02-55 requires manifest/metadata to match the exported files without exposing private data. Commit `3341784` replaces the worker source projection in migration 0167 and emits manifest version 2 with these fields. Static review confirms date/tags stay behind `media_actor_can_export`, album title has a live album read-access predicate, and no direct table grants were added. The focused PostgreSQL metadata/ACL test passed 1/1 against a fresh database after a fixture correction, and the isolated worker/ZIP tests passed 2 files / 9 tests, as recorded in the Build Report. Lint, typecheck, build, all 89 Vitest tests, requirements 11/11, Python compilation, diff check, and changed-code credential scan also passed. The broader DB suite had 68/69 pass before the fixture-only correction and was not rerun; the focused corrected test passed.
- Independent verification: Current-HEAD GitHub Actions run 47044038817 completed successfully. The `verify` job reports `npm run test:db`, `npm test`, lint, typecheck, build, Playwright, and auth steps all successful. The database command runs the exact focused resolver/ACL test identified above.
- Actual behavior: The committed worker emits album `{id,title}` and per-media `memoryDate` and `tags` in `manifest.json`. Album title is returned only while the actor has the checked album read scope; the resolver uses the current media export predicate for each item. The migration's conditional grant for an existing runtime role and the provisioner's explicit grant are consistent with the unchanged function argument signature. GitHub Actions run 47044038817 for HEAD completed successfully; its `npm run test:db` step executes `scripts/integration_db.py`, whose unittest suite includes `test_m02_media_export_source_includes_only_authorized_metadata`, and its `npm test` step also passed. I reviewed that exact test and the current resolver/worker code.
- Expected behavior: Include permitted, source-linked album and media metadata in the export package or provide a documented combined export path that satisfies AC-M02-55, while filtering all metadata by the same current authorization rules as the media.
- Reproduction steps: `test_m02_media_export_source_includes_only_authorized_metadata` passed in the successful CI `npm run test:db` run on the current HEAD. The worker/ZIP unit tests in the same successful CI run verify manifest v2 fields.
- Impact: The prior omission of required metadata is corrected, and the focused database regression plus worker manifest tests pass on the current source checkpoint.
- Recommended fix: No further fix required for this finding; preserve the worker-only resolver, source-linked manifest fields, and current-authorization checks.
- Verification criteria: A built media export includes permitted, source-linked album and per-media metadata with stable source IDs; tags/dates match the database snapshot; unauthorized or private metadata is absent; the combined export passes AC-M02-55. Worker/ZIP and focused PostgreSQL migration/ACL checks passed in the successful CI run on the current HEAD; the main metadata acceptance criteria are met.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0` (implementation changes were uncommitted when first detected)
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee` (CI run 47044038817 completed successfully)

### REV-0012 — Export cannot cover the full authorized media library

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; M02 BRD section 13.2 (P0 full-library export option)
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0168_m02_library_export_scope.sql`, `db/migrations/0169_m02_library_export_capacity.sql`, `db/migrations/0172_m02_paginated_library_exports.sql`, `src/modules/m02/media/service.server.ts`, `src/modules/m02/media/export-worker.server.ts`, `src/app/media/export-jobs.tsx`, `src/app/media/gallery.tsx`, `src/app/media/album-editor.tsx`
- Original evidence (before remediation): M02 BRD section 13.2 explicitly lists “Export toàn bộ phạm vi thư viện mà tài khoản có quyền xuất” (export the full library scope the account is permitted to export; line 711). The queue schema restricts `scope` to `selection` or `album` (`0161_m02_media_export_requests.sql:7`), and request creation rejects every other scope (`0162_m02_media_export_request_concurrency.sql:18`). The service input type likewise permits only `selection | album` (`service.server.ts:160-185`). The UI exposes the control only for gallery selection and album detail (`gallery.tsx:1935`, `album-editor.tsx:276`); selection requests cap at 100 items and album snapshots cap at 1,000. No M02 library-wide request path was found.
- Current implementation evidence: Migrations 0168, 0169, and 0172 add a library scope, durable authorized snapshot, keyset pages, and resumable multipart checkpoints. The Build Report records focused fresh-PostgreSQL and desktop/mobile checks for a 1,005-item library, private exclusion, pagination, multipart progress, and execution ACL. The code and reported evidence address the original gap; this review did not rerun the database-mutating reproduction.
- Actual behavior: The original finding described the pre-implementation behavior. Current source includes a library-scope job, durable snapshot, and paginated worker. In successful GitHub Actions run 47044038817 for HEAD, `npm run test:db` executed `test_m02_library_export_snapshots_all_downloadable_media_across_albums` (1,005 authorized items, private exclusion, paging, multipart checkpoints, progress, and delivery ACL), and `npm test` executed the 1,005-item worker ZIP test. Static review confirms the code path uses the authorized durable snapshot and rechecks delivery ACL. The acceptance criteria are verified.
- Expected behavior: Provide a bounded asynchronous library-scope export that enumerates only the actor's currently exportable media, records requested/exported/skipped counts, and preserves the same execution-time and delivery-time authorization checks as selection and album jobs.
- Reproduction steps: The historical reproduction applied before migrations 0168/0169/0172. The CI run executed the fresh-PostgreSQL integration reproduction on its isolated runner; its matching unit test exercised the 1,005-item ZIP worker. No local database mutation was performed.
- Impact: The original P0 gap is addressed and verified by the current implementation, the successful current-HEAD database integration run, and the worker regression test.
- Recommended fix: Add a distinct library scope with bounded snapshot/pagination and per-item authorization checks; do not emulate it by silently truncating to the first 100 selected media or by exporting inaccessible items.
- Verification criteria: A library-scope job includes all authorized originals across albums and unassigned media, skips inaccessible/deleted items without revealing their identity, handles a library larger than the single-selection cap through bounded processing, reports accurate requested/exported/skipped counts, and rechecks authorization before delivery.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Verification: GitHub Actions run `47044038817` on this HEAD; PostgreSQL integration and Vitest steps succeeded.

### REV-0013 — Batch export jobs cannot include requested variants

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; M02 BRD section 13.2 export package requirements
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0171_m02_media_export_variants.sql`, `src/modules/m02/media/service.server.ts`, `src/modules/m02/media/export-worker.server.ts`, `src/app/media/export-jobs.tsx`
- Original evidence (before remediation): BRD section 13.2 lists downloading an authorized created variant and requires the export package to include a selected variant when requested (lines 709 and 715). The request/service shape contains only `scope`, `albumId`, and `mediaIds` (`service.server.ts:160-185`); the job schema stores no requested variant choice. The worker's `resolve_media_export_source` query joins only `binary_objects.purpose='original'` (`0163_m02_media_export_worker_leases.sql:44-60`), and its source type and ZIP item contain no variant ID (`export-worker.server.ts:18-35`). `MediaExportJobs` exposes no variant selection control. A separate variant read path does not allow a user to request that variant in the multi-item or album ZIP job.
- Current implementation evidence: Migration 0171 stores and validates requested variant choices; the worker resolves the exact selected ready variant, and the UI exposes Original/processed choices. The Build Report records focused tests, including exact variant bytes with no original substitution, plus database and UI integration evidence. This review did not rerun the database-mutating reproduction.
- Actual behavior: The original finding described the pre-implementation behavior. Current source carries requested variant choices through the worker and resolves the selected source. Successful current-HEAD CI run 47044038817 executed `test_m02_media_export_artifact_acl_at_completion_and_delivery`, which verifies an authorized requested variant is resolved and delivery is denied after grant revocation; `npm test` executed the worker test asserting the exact variant bytes and metadata enter the ZIP with no original substitution. The acceptance criteria are verified.
- Expected behavior: Let the user select an authorized variant for a package item and ensure the worker resolves, reads, hashes, and records that exact variant under current authorization rules; preserve the original only when it is the requested source.
- Reproduction steps: The historical reproduction applied before migration 0171. The successful CI run executed the exact-variant PostgreSQL integration reproduction on its isolated runner and the worker ZIP test. No local database mutation was performed.
- Impact: The original variant-selection gap is addressed and verified by the current implementation, database authorization regression, and worker ZIP test.
- Recommended fix: Extend the export request snapshot and item manifest with an explicit source choice/variant ID; recheck current export permission and variant readiness during worker resolution and completion, and include only the requested authorized bytes.
- Verification criteria: A request for an authorized variant places that exact variant bytes and metadata in the ZIP; the original is not substituted; unavailable or unauthorized variants are rejected or counted as skipped without revealing private metadata; revocation during processing prevents delivery.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Verification: GitHub Actions run `47044038817` on this HEAD; PostgreSQL integration and Vitest steps succeeded.

### REV-0014 — Expired export jobs remain marked ready

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export Job states)
- Related Decision / AC: D14; M02 BRD section 13.2 export lifecycle
- Severity: HIGH
- Status: FIXED_PENDING_REVIEW
- Affected files: `db/migrations/0170_m02_media_export_expiry_status.sql`, `src/modules/m02/media/service.server.ts`, `src/app/media/export-jobs.tsx`, `src/server/media-export-artifact-http.server.ts`
- Original evidence (before remediation): BRD section 13.2 requires the export job lifecycle to convey `Expired` (state names may change, but the meaning must remain; line 713). Worker finalization gives artifacts a 24-hour lifetime (`export-worker.server.ts:147`). The artifact lookup filters out rows whose expiry has passed (`0164_m02_media_export_artifacts.sql:172`), while the progress listing returns stored status/counts and no expiry field (`0165_m02_media_export_progress_listing.sql:2-18`; `service.server.ts:187-214`). The UI status union has no expired state and continues to show the download link for every `completed` job (`export-jobs.tsx:6-23,139-143`).
- Current implementation evidence: Migration 0170 adds expiry to actor-scoped progress and returns an effective `expired` state for a completed artifact that is missing or expired; the UI labels it and hides its download action. The Build Report records `MigrationIntegrationTests.test_m02_media_export_artifact_acl_at_completion_and_delivery` passing in the fresh PostgreSQL suite and `npx playwright test --config playwright.media.config.ts e2e/media-export-jobs-ui.spec.ts` passing 4/4 desktop/mobile cases. The unit HTTP boundary returns 404 for a null artifact, but there is no single test that carries an expired artifact from the real DB projection through the HTTP handler. This review did not rerun DB/browser tests.
- Actual behavior: The database regression sets an artifact expiry in the past, asserts the actor-scoped progress row reports `expired`, and confirms the artifact read function returns no row. The media UI test asserts the expired label and absence of a ZIP download link; the valid completed multipart job retains its part links. The missing combined DB-to-HTTP expiry case and independent rerun remain outstanding.
- Expected behavior: Expiration must be reflected in the job listing and UI so the user can distinguish a ready artifact from an expired one; the expired artifact must remain unavailable for download.
- Reproduction steps: The Build Report records the focused PostgreSQL expiry/read-denial case and the media UI E2E passing 4/4 on desktop/mobile. `src/server/media-export-artifact-http.test.ts` covers the generic null-artifact 404 boundary, not an expired row through the live projection. This reviewer did not rerun the database/browser cases because they mutate local PostgreSQL/Storage.
- Impact: Source, database, and UI checks support the fix, but expiry is not directly tested end-to-end from the actor-scoped DB projection through HTTP response. Independent verification remains outstanding.
- Recommended fix: Expose expiry in the actor-scoped progress projection and return an effective `expired` state for expired artifacts; update the UI to label the job and omit its download link. Keep the server-side expiry and ACL checks authoritative.
- Verification criteria: An expired completed artifact is listed as `expired`, the UI shows that state without a download link, and the download endpoint releases no bytes; a non-expired completed artifact remains downloadable when authorized.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

### REV-0015 — Expired M02 export cleanup is not scheduled

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; M02 BRD section 13.2 export lifecycle and privacy rules
- Severity: MEDIUM
- Status: OPEN
- Affected files: `db/migrations/0173_m02_expired_export_artifact_cleanup.sql`, `scripts/cleanup_media_exports.py`, deployment/runtime configuration
- Evidence: M02 artifacts are written to the private `media-exports` bucket and assigned a 24-hour `expires_at` (`export-worker.server.ts:139-148`, `0164_m02_media_export_artifacts.sql:5-14`). The download query rejects expired rows. Migration 0173 and `scripts/cleanup_media_exports.py` now provide bounded leased cleanup with Storage deletion before row acknowledgement, retry after missing objects, and lease release on failure. The Build Report records focused database and Storage checks. No production schedule or managed runtime configuration invokes this operator runner.
- Actual behavior: The repository now supports safe operator-run cleanup, but expired M02 artifacts remain until an operator invokes the script; no production schedule is configured.
- Expected behavior: Expired M02 ZIP objects and their artifact records are removed through a bounded, failure-safe maintenance path that retains active artifacts and the export job's lifecycle history.
- Reproduction steps: Inspect the checked-in runtime/deployment configuration: no schedule invokes `scripts/cleanup_media_exports.py`. Without manually running that command, an expired artifact remains in private Storage and its row remains until an operator starts cleanup.
- Impact: Without a recurring production invocation, exported copies remain stored beyond their advertised 24-hour availability and private Storage usage grows without bound.
- Recommended fix: Schedule the existing bounded cleanup runner in the managed runtime and verify its operational monitoring and retry policy.
- Verification criteria: Configure the supported production runtime to invoke the cleanup runner on a recurring schedule; verify expired artifacts are cleaned in bounded batches, failure retries work, and active artifacts, source media, and job history remain intact.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

### REV-0016 — Photobook create UI silently limits text fields

- Stage: Stage 05
- Module: M01 Photobook — Create
- Related Task: OS-RSDNDV (child of OS-MM79TK)
- Related BRD: M01 Photobook & Diary BRD, section 4.2; approved Master Spec, section 4.2 and PB-02
- Related Decision / AC: M01 AC-01 and AC-68
- Severity: MEDIUM
- Status: OPEN
- Affected files: `src/app/photobooks/photobook-library.tsx`, `src/modules/m01/photobook/service.server.ts`, `db/migrations/0175_m01_photobook_private_create.sql`, `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md`
- Evidence: The approved field policy requires a non-empty safe title and optional safe description, but says concrete text limits belong in shared UX/operations policy and must not silently reject valid content (`Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md:263-275`). The Create UI applies `maxLength={120}` to title and `maxLength={2000}` to description (`photobook-library.tsx:112-116`), with no visible limit policy or character counter. The service validates title non-empty and description type but does not apply these maximums (`service.server.ts:55-69`); the table has no corresponding maximum-length constraints (`0175_m01_photobook_private_create.sql:5-10`). No approved 120/2000-character policy was found in the M01 BRD or Master Spec.
- Actual behavior: The browser stops accepting title text after 120 characters and description text after 2,000 characters, while the authenticated API and database accept longer values. Users cannot submit such values through this form and receive no explanation that a limit exists.
- Expected behavior: Use a documented, approved limit consistently across UI, service, and database with clear pre-submit guidance; until such a limit is approved, do not silently constrain these fields in the browser.
- Reproduction steps: Open `/photobooks`, enter a title longer than 120 characters or description longer than 2,000 characters, and observe the input stop accepting additional text. The same values pass the current service validation by static inspection.
- Impact: The create flow rejects content the approved spec does not currently limit, and browser/API behavior diverges.
- Recommended fix: Remove these ad hoc `maxLength` values or establish a shared documented limit and enforce/report it consistently at all input boundaries.
- Verification criteria: The UI, HTTP/service validation, and database agree on approved field limits; users can see any limit before submission, and valid content is not silently truncated.
- First detected commit: `36b5db4410f5e8c6f38ef4e34716d9caff668b4e`
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

### REV-0017 — Failed library-part checkpoint can orphan an uploaded ZIP

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-VYRWHC (child of OS-XH806W)
- Related BRD: M02 BRD, section 13.2 (Export lifecycle and authorized full-library export)
- Related Decision / AC: D14; OS-XH806W AC 1 and AC 3 (durable processing and current authorization)
- Severity: MEDIUM
- Status: OPEN
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `db/migrations/0166_m02_media_export_cancellation.sql`, `db/migrations/0172_m02_paginated_library_exports.sql`
- Evidence: In `MediaExportWorker.processLibrary`, `flush` uploads a part to `media-exports` before calling `complete_media_export_library_part` (`export-worker.server.ts:264-325`). Migration 0172 rechecks current media authorization and raises `media export authorization changed` before inserting the part checkpoint/artifact (`0172_m02_paginated_library_exports.sql:407-414`). When both checkpoint attempts fail, the worker calls `can_remove_cancelled_media_export_artifact` and removes the object only if that helper returns true; migration 0166 defines it to require job status `cancelled` and no artifact row (`0166_m02_media_export_cancellation.sql:49-63`). `flush` then returns false, and callers at the part-flush sites return `unknown` directly, bypassing the catch that would mark the job failed. Existing worker tests cover successful library parts and cancellation cleanup, but no test covers non-cancelled checkpoint rejection after upload.
- Actual behavior: If export permission is revoked after a part is uploaded but before its checkpoint transaction, the checkpoint rejects the part. The cleanup helper returns false while the job is still processing, and the worker returns `unknown` without deleting or recording the uploaded object. The export job retains its lease until expiry, and the cleanup path for expired artifact rows cannot discover this unreferenced object.
- Expected behavior: A failed library-part checkpoint must resolve the job/lease safely and remove an unreferenced uploaded object, while preserving any object whose checkpoint committed despite a lost response.
- Reproduction steps: In an isolated integration fixture, let the worker upload a library part, revoke download permission before `complete_media_export_library_part`, and observe the checkpoint fail. Assert the object is removed or durably tracked for cleanup, the job does not remain processing until lease expiry, and a committed part is never removed on a lost response.
- Impact: Revoked media may remain in untracked private export bytes beyond the advertised artifact lifetime, and failed library jobs can leave Storage objects that database cleanup cannot enumerate.
- Recommended fix: Add a lease-fenced failure and orphan-removal path for rejected checkpoints that distinguishes a committed-but-ambiguous checkpoint from an unreferenced object; add a worker/database/Storage regression for the revocation timing.
- Verification criteria: The isolated race test proves a rejected checkpoint leaves no untracked object and resolves the job, while a lost response after commit retains the referenced object and normal cancellation cleanup still works.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

### REV-0018 — Published Photobooks are unreadable to Viewers

- Stage: Stage 05
- Module: M01 Photobook — Reader and access projection
- Related Task: OS-RSDNDV; follow-on Published Reader implementation
- Related BRD: M01 Photobook & Diary BRD, sections 3.2, 5.3, and 5.4
- Related Decision / AC: D06, D07; M01 AC-03 (authorized Book/Page reads)
- Severity: HIGH
- Status: OPEN
- Affected files: `db/migrations/0175_m01_photobook_private_create.sql`, `src/modules/m01/photobook/service.server.ts`, `src/server/photobook-http.server.ts`
- Evidence: The approved BRD defines Viewer as a person permitted to read Published (`OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md:169`), says Viewers/Commenters must not see Draft in the Overview (`:383`), and specifies Published Reader for authorized readers (`:396`). Migration 0175 permits status `published` (`0175_m01_photobook_private_create.sql:11`), but `list_photobooks` and `read_photobook` both require the actor to be the owner or have an active `editor` grant regardless of book status (`:118-122`, `:150-154`). `read_photobook` returns live `m01.pages` rows (`:140-145`) instead of an immutable publication snapshot; the query also serializes every page's content after checking the Book grant, with no Page-level authorization predicate. This does not yet have a reproducible private-Page override path because that M01 command is not implemented, but the projection will need Page filtering when that feature is added (BRD section 9.5 and AC-46). No M01 publish command or publication snapshot is implemented in current source.
- Actual behavior: An actor with a valid Viewer/Commenter grant can pass the shared resource read check, but the M01 list/detail projections still exclude them. If a Photobook is Published, the Viewer cannot list or open it. Simply allowing Viewer access would return current draft page rows, which would violate the stable-publication and draft-privacy rules.
- Expected behavior: Owners/Editors can access authorized Draft content; Viewers/Commenters can list and read only the stable Published snapshot, and must not see Draft content or pages private to them.
- Reproduction steps: In an isolated fixture, create a Photobook, grant a second actor Viewer access, set up a Published snapshot/state, then call authenticated `GET /api/photobooks` and `GET /api/photobooks/{bookId}` as that actor. Current list/detail SQL excludes the actor. Verify that a correct fix serves only the Published snapshot while Draft remains hidden.
- Impact: The required Published Reader is unavailable to the Viewer/Commenter roles, blocking a core M01 P0 reading and sharing path.
- Recommended fix: Add a role- and publication-aware read projection that selects immutable Published content for Viewers/Commenters and retains the existing owner/editor Draft path; do not expose live Draft pages to published readers.
- Verification criteria: Owner/Editor Draft access continues; authorized Viewers/Commenters can list and read an immutable Published snapshot; they cannot read Draft content; post-publication edits do not change the existing snapshot; revoked grants deny reads and reveal no private metadata.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

### REV-0019 — Whitespace-only Photobook title has no validation feedback

- Stage: Stage 05
- Module: M01 Photobook — Create UI
- Related Task: OS-RSDNDV
- Related BRD: M01 Photobook & Diary BRD, section 13.2 (Photobook Management)
- Related Decision / AC: M01 AC-02
- Severity: MEDIUM
- Status: OPEN
- Affected files: `src/app/photobooks/photobook-library.tsx`
- Evidence: Approved AC-02 requires a whitespace-only title to be rejected with clear validation (`OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md:1242`). The form marks the input `required` at `photobook-library.tsx:113`, disables submit when `!title.trim()` at `:125`, and `createBook` silently returns for an empty trimmed title at `:62-65`. There is no title-validation message or invalid-state rendering. `e2e/photobook-ui.spec.ts` covers a successful create and privacy denial but has no whitespace-title case.
- Actual behavior: Entering only spaces disables the Create button and the submit handler also returns without sending a request. The page gives no explanation that the title is invalid.
- Expected behavior: A whitespace-only title must not create a Book, and the form must clearly tell the user to enter a non-blank title.
- Reproduction steps: Open `/photobooks`, enter one or more spaces in `Tên photobook`, and observe the disabled create button with no validation message. Attempt submission by keyboard; the handler returns without feedback.
- Impact: Users cannot understand why creation is unavailable, contrary to the approved form-validation requirement.
- Recommended fix: Render an inline, accessible validation message when the title contains no non-whitespace characters, and clear it when the user enters a valid title.
- Verification criteria: A UI regression enters whitespace only and confirms no POST is made and a clear accessible validation message is shown; entering a valid title clears the message and creates the Book normally.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

### REV-0020 — Photobook privacy E2E is not run in CI

- Stage: Stage 05
- Module: M01 Photobook — Library/create/open integration
- Related Task: OS-RSDNDV
- Related BRD: M01 Photobook & Diary BRD, sections 5.3–5.4 and 13.5
- Related Decision / AC: M01 AC-41, AC-45; OS-RSDNDV acceptance criterion 5
- Severity: MEDIUM
- Status: OPEN
- Affected files: `.github/workflows/quality.yml`, `playwright.config.ts`, `playwright.media.config.ts`, `e2e/photobook-ui.spec.ts`
- Evidence: The quality workflow runs `npm run test:e2e` at `.github/workflows/quality.yml:36` and starts PostgreSQL only afterward at `:37`. That script uses the default `playwright.config.ts`, whose `testMatch` is only `scaffold.spec.ts` (`:5`). The M01 test is listed only in the desktop/mobile projects of `playwright.media.config.ts` (`:27`, `:47`), and no CI step invokes that config. The Build Report records a local 2/2 Photobook browser run; current-HEAD CI success therefore does not execute this privacy/UI regression.
- Actual behavior: CI can pass while the Photobook create/list/open cross-account privacy and responsive browser checks are failing or absent.
- Expected behavior: The M01 two-account browser regression should run in CI against a disposable authenticated database environment, including both desktop and mobile projects.
- Reproduction steps: Inspect `.github/workflows/quality.yml`: `npm run test:e2e` precedes `db:start`; then inspect the default Playwright config and confirm it matches only the scaffold test. `photobook-ui.spec.ts` is selected only by the media config, which the workflow never invokes.
- Impact: Later changes can regress the M01 privacy boundary, persistence, or responsive flow without failing the required quality gates.
- Recommended fix: Add a dedicated CI step/configuration that provisions the isolated M01 E2E prerequisites and executes `photobook-ui.spec.ts` in both desktop and mobile projects.
- Verification criteria: A successful CI run visibly executes the M01 Photobook test in desktop and mobile projects against a disposable database, and a deliberate failing assertion in that spec causes the workflow to fail.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`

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

## M01 Photobook Create/List/Open Review — 2026-12-03

- Reviewed source commits `0f010a2d2149223d9357154b174df8f82f59586f` and `36b5db4410f5e8c6f38ef4e34716d9caff668b4e`, plus the verification record at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`. Knowns tasks OS-MM79TK and OS-RSDNDV are in review with their implementation criteria checked. Static review covered the database security-definer functions, server validation and same-origin/session/rate-limit boundary, private resource creation, stable opening page, and responsive library/detail flows.
- The approved M01 field policy says text limits must be agreed in UX/operations documentation and must not be silently imposed. The UI's 120-character title and 2,000-character description `maxLength` settings are not shared by server/database validation and have no approved policy or visible limit guidance; added finding REV-0016 (MEDIUM, OPEN).
- Independently ran `npm test -- src/modules/m01/photobook/service.test.ts src/server/photobook-http.test.ts`: 2 files / 9 tests passed. This is a non-mutating unit run and does not cover the UI max-length mismatch. I did not rerun the fresh PostgreSQL or browser E2E cases because they write randomized data to local PostgreSQL; their reported passes remain attributed to the Build Report.
- Current counts: Open High 3 (REV-0012, REV-0013, REV-0014), Open Medium 2 (REV-0015, REV-0016), Fixed Pending Review 7 (REV-0001, REV-0004, REV-0005, REV-0006, REV-0007, REV-0008, REV-0010), Verified Fixed 4 (REV-0002, REV-0003, REV-0009, REV-0011). M01 P0 remains incomplete; continue reconciling the open M02 export findings and subsequent M01 checkpoints.


## M02 Export Reconciliation Review — 2026-12-03

- Rechecked HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`; working tree changes remain limited to this findings file. Read the current source for paginated library exports, variant selection, expiry handling, and cleanup, alongside the corresponding Build Report checkpoints.
- REV-0012, REV-0013, and REV-0014 move to `FIXED_PENDING_REVIEW`: the source implements the reported behavior and the Build Report records targeted database/UI evidence, but this review did not rerun those database-mutating reproductions. REV-0015 remains OPEN for the absent production schedule; the local operator runner and its reported database/Storage tests now exist.
- Static review found REV-0017: a rejected library-part checkpoint after Storage upload removes the object only for cancelled jobs, then returns `unknown` before the worker's failure handler. The worker unit suite passed 1 file / 8 tests; it has no non-cancelled checkpoint-rejection test. No database, migration, Docker, or E2E test was run in this checkpoint. Older pending findings REV-0006, REV-0007, REV-0008, and REV-0010 were also reconciled against newer report evidence; all remain `FIXED_PENDING_REVIEW` pending independent checks.
- Counts: Open Critical 0, High 0, Medium 3 (REV-0015, REV-0016, REV-0017), Low 0; Fixed Pending Review 10; Verified Fixed 4. Next: continue reviewing remaining M02 findings and the next committed checkpoint; independently verify pending items only with non-conflicting reproduction conditions.


## M01 Published Reader Access Review — 2026-12-03

- Rechecked current source at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`; no newer commit is present. Knowns tasks OS-MM79TK and OS-RSDNDV remain in review, with their current slice ACs checked; the library UI task notes that Editor/sharing/publishing remain future work.
- The approved M01 BRD defines Viewer/Commenter access to Published and denies them Draft access. Static review of migration 0175 found both actor-scoped list/detail functions hard-code owner/Editor access regardless of status, while detail returns live page rows. Opened REV-0018 (HIGH) for the missing role-aware Published Reader projection and stable publication snapshot. This is not independently reproduced against PostgreSQL; no DB or E2E test was run because the active task state does not establish an isolated safe database window.
- REV-0011 is currently `FIXED_PENDING_REVIEW` in the findings file; the prior conversation note describing it as verified was stale. No status change was needed. Counts: Open Critical 0, High 1 (REV-0018), Medium 3 (REV-0015, REV-0016, REV-0017), Low 0; Fixed Pending Review 10; Verified Fixed 4. Continue with the next M01/M02 checkpoint and independently reproduce pending findings when a safe isolated environment is available.


## M01 Page-Level Access Review — 2026-12-03

- Rechecked the M01 read projection and the BRD Page Manager rule (D08; PB-05). The current projection reads Page rows after checking only the Book resource; the base M10 reader supports ACL checks per resource. However, this M01 slice does not yet expose a Page permission-override command, so no separate exploitable page-override finding is opened at this checkpoint. REV-0018's verification criteria already require Page privacy to remain enforced when the Published Reader is implemented.
- HEAD remains `d17dd73d933f0cd5d4578ef77462c2096aca5aee`; the only worktree change is this reviewer-owned findings file. Counts remain Open High 1, Medium 3, Fixed Pending Review 10, Verified Fixed 4. Next review the next committed M01 editor/page-permission slice and rerun the relevant isolated authorization cases when safe.


## M01 Quality-Gate Status Follow-up — 2026-12-03

- At HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`, GitHub Actions runs 47043910213 (source commit `36b5db4410f5e8c6f38ef4e34716d9caff668b4e`) and 47044038817 (current report commit) both report `completed / success`. Their `verify` jobs show successful lint, typecheck, Vitest, requirements, repository audit, npm audit, build, Playwright, database migration/integration, and auth steps.
- These successful project gates support the M01 create/list/open checkpoint, but do not establish the specific Published Viewer behavior in REV-0018 or the longer-text browser behavior in REV-0016. No local database, browser, or E2E tests were run in this review turn.
- Counts remain Open High 1 (REV-0018), Medium 3 (REV-0015, REV-0016, REV-0017), Fixed Pending Review 10, Verified Fixed 4. Next: review the next committed M01 Editor/Page Manager checkpoint and verify its publication and page-ACL coverage.


## M02 Export Metadata Verification — 2026-12-03

- Reviewed current source at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`: the 0167 resolver returns source-linked tags/date behind `media_actor_can_export`, and album title only under the actor's current album read check; the worker writes those fields to manifest v2. The focused integration test in `scripts/integration_db.py` checks authorized album title/date/tag values and suppresses album title after the resource becomes conditional.
- GitHub Actions run 47044038817 for HEAD completed successfully. The `npm run test:db` step executes the full unittest entrypoint containing `test_m02_media_export_source_includes_only_authorized_metadata`; `npm test` covers the worker manifest tests. Marked REV-0011 `VERIFIED_FIXED` based on reviewed code plus the executed reproduction conditions. No local database mutation was performed.
- Counts: Open Critical 0, High 1 (REV-0018), Medium 3 (REV-0015, REV-0016, REV-0017), Low 0; Fixed Pending Review 9; Verified Fixed 5. Continue with the next M01/M02 checkpoint and remaining independent reproductions.

## M02 Library and Variant Export Verification — 2026-12-03

- Reconciled REV-0012 and REV-0013 against successful GitHub Actions run `47044038817` for HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`. The workflow's `npm run test:db` executes the full `scripts/integration_db.py` suite, including `test_m02_library_export_snapshots_all_downloadable_media_across_albums` and `test_m02_media_export_artifact_acl_at_completion_and_delivery`; its `npm test` step runs the worker ZIP regressions.
- The library integration asserts a 1,005-item authorized snapshot, excludes a partner's private media, pages the snapshot, commits two resumable parts, verifies counts and delivery ACL, and rejects a now-inaccessible source. The worker regression packages 1,005 items into two parts. Marked REV-0012 `VERIFIED_FIXED`.
- The variant integration checks that the requested authorized variant is resolved and then denies artifact delivery after grant revocation. The worker test checks exact variant bytes and manifest metadata and confirms the original bytes are absent. Marked REV-0013 `VERIFIED_FIXED`.
- The default Actions Playwright command only matches `e2e/scaffold.spec.ts`; `e2e/media-export-jobs-ui.spec.ts` is included only by `playwright.media.config.ts`. Therefore REV-0014 remains `FIXED_PENDING_REVIEW` pending UI status/download verification, despite the database expiry regression being exercised in the full PostgreSQL suite. No local DB/E2E test was run.
- Counts: Open High 1 (REV-0018), Medium 3 (REV-0015, REV-0016, REV-0017); Fixed Pending Review 7; Verified Fixed 7.

## REV-0008 Concurrent Storage RSS Evidence Review — 2026-12-03

- Reconciled the latest Build Report against source at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`. The report records commit `443096510eec1e31db8394e485675056aac36d40` running two near-maximum (522,190,848-byte) worker paths simultaneously through actual loopback Storage upload, two-pass reads, ZIP streaming, artifact upload/read-back, and delivery. Reported aggregate peak RSS is 126,488,576 bytes (120.6 MiB; +60.7 MiB). The test uses a synthetic DB/ACL projection and stores a local measurement artifact.
- Static review of current `MediaExportWorker` confirms source media are inspected as streams and reopened as ZIP sources; ZIP and Storage streams use 64 KiB chunks. `compose.yaml` defines a single local worker service with restart behavior, but no explicit replica/memory cap, and no managed production concurrency policy is present.
- Did not rerun the RSS integration because it writes synthetic objects to local Docker Storage; the review brief prohibits changes to Docker volumes. CI run `47044038817` does not include the dedicated RSS integration. Therefore REV-0008 stays `FIXED_PENDING_REVIEW`: the streaming implementation and new benchmark materially address the reported amplification, but the benchmark is not independently reproduced and runtime/authorization applicability remains unresolved. Counts remain Open High 1, Open Medium 3, Fixed Pending Review 7, Verified Fixed 7.

## REV-0010 Live DB and Storage Race Evidence Review — 2026-12-03

- Reconciled the latest Build Report and current integration source at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`. `integration/media-export-artifact-live.test.ts` contains a real PostgreSQL/private-Storage test that pauses after upload, then checks cancellation wins (cancelled status, no artifact row, object removed, source preserved) and completion wins (completed status, artifact retained, authenticated handler delivers source bytes). The Build Report records 1 file / 3 integration tests passing. `integration/media-export-cancellation-storage.test.ts` separately exercises actual Storage with mocked DB outcomes and is reported 2/2 passing.
- The database cancellation integration and desktop/mobile UI evidence are also recorded in the report. Current quality workflow does not run the dedicated `test:m02:artifact-live` or `test:m02:storage-race` commands. These regressions modify local PostgreSQL and private Storage, so this review did not execute them under the brief's no-DB/no-Docker-volume-change rule.
- The test code and reported execution materially close the previous evidence gap, but independent reproduction is still required before `VERIFIED_FIXED`; REV-0010 remains `FIXED_PENDING_REVIEW`. Counts are unchanged: Open High 1, Open Medium 3, Fixed Pending Review 7, Verified Fixed 7.

## REV-0014 Expiry Path Coverage Reconciliation — 2026-12-03

- Inspected the current migration regression, media UI E2E, and artifact HTTP/service tests at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`. The PostgreSQL test explicitly advances the artifact expiry and checks effective job status `expired` plus no row from the artifact-read function. The UI E2E checks the expired label, removes the expired ZIP link, and retains links for an unexpired multipart job. The HTTP unit test verifies a null artifact maps to 404, but it does not exercise an expired DB row through the handler.
- The Build Report records the fresh randomized PostgreSQL suite and dedicated media UI E2E (4/4 desktop/mobile) passing; current CI's default Playwright config does not include this dedicated media test. These results are credible test evidence but not a single end-to-end expiry path or an independent reviewer rerun.
- REV-0014 remains `FIXED_PENDING_REVIEW` pending an isolated DB-to-HTTP expiry check. No local database or browser test was run. Counts unchanged: Open High 1, Open Medium 3, Fixed Pending Review 7, Verified Fixed 7.

## REV-0001 Verification Criteria Reconciliation — 2026-12-03

- Audited REV-0001 against its explicit verification criterion at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`. The current worker unit test simulates a database commit followed by a lost response and confirms retry preserves the uploaded artifact. The PostgreSQL test separately calls the real completion function twice with identical arguments and confirms the artifact remains readable. Successful current-HEAD CI run `47044038817` executes both the default Vitest and full DB integration steps.
- These tests cover the worker retry and real SQL idempotence separately, but no test combines the lost-response worker path with the actual SQL function. Since the finding's verification criterion explicitly requires that combined case, corrected the inconsistent `VERIFIED_FIXED` label to `FIXED_PENDING_REVIEW`. No DB or Storage test was run locally under the no-mutation rule.
- Counts: Open High 1, Open Medium 3, Fixed Pending Review 8, Verified Fixed 6.

## REV-0004–0007 M02 Runtime Evidence Reconciliation — 2026-12-03

- Rechecked current source/configuration and the Build Report at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`. REV-0004 has a private local Storage bucket bootstrap and a reported 6/6 Storage integration pass, but no production bucket provisioning/deployment path is present. REV-0005 renews leases during item processing and before upload, but no delayed packaging/upload test proves a second worker cannot reclaim while side effects are in flight.
- REV-0006 now records the reported live PostgreSQL + private Storage + real worker + authenticated HTTP regression (1 file / 3 tests), including grant revocation during Storage verification with no bytes released. Existing handler tests cover cross-site and unauthenticated requests. This reviewer did not rerun the DB/Storage suite; the default CI workflow also does not invoke `test:m02:artifact-live`.
- REV-0007's Compose profile starts a supervised local worker when explicitly enabled. No production scheduler/managed worker configuration is checked in, so the operational deployment criterion remains incomplete.
- Kept REV-0004/5/6/7 at `FIXED_PENDING_REVIEW`; the evidence does not independently satisfy production provisioning, lease side-effect fencing, and reviewer's independent DB/Storage reproduction. No DB, Storage, or Docker test was run. Counts remain Open High 1, Open Medium 3, Fixed Pending Review 8, Verified Fixed 6.

## M01 Whitespace Title Validation Review — 2026-12-03

- Rechecked the M01 create form at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee` against approved AC-02. The controlled title state disables Create for whitespace-only input, and `createBook` returns without a request, but the form renders no validation feedback or invalid state. The required attribute does not provide a message for whitespace because the value is non-empty; the button is disabled before native submission.
- `e2e/photobook-ui.spec.ts` covers valid creation and unauthorized access only; it has no whitespace-title assertion. No browser test was run because the E2E creates database records and static source evidence is sufficient to identify the missing feedback.
- Added REV-0019 (MEDIUM, OPEN). Counts: Open Critical 0, High 1 (REV-0018), Medium 4 (REV-0015, REV-0016, REV-0017, REV-0019), Low 0; Fixed Pending Review 8; Verified Fixed 6. The next review should inspect the next stable implementation checkpoint and track whether the create form adds accessible validation.

## M01 CI E2E Coverage Review — 2026-12-03

- Compared the current default quality workflow and Playwright configs at HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee`. CI runs `npm run test:e2e`, whose config matches only `e2e/scaffold.spec.ts`; the workflow starts the database after that step. The two-account `e2e/photobook-ui.spec.ts` is selected by `playwright.media.config.ts` for desktop and mobile, but no CI step invokes that config.
- Confirmed against completed GitHub Actions run `47044038817` (job `verify`, success): step 14 `npm run test:e2e` completed successfully, and step 15 `npm run db:start` followed it. The green run therefore corroborates execution of the default scaffold-only Playwright command, not the Photobook UI suite.
- The Build Report records a local desktop/Pixel 7 Photobook run 2/2 against authenticated local PostgreSQL. That verifies the task run but does not make the test a regression gate. I did not run E2E because it writes database records and the active developer work could not be determined safely.
- Added REV-0020 (MEDIUM, OPEN) for missing CI execution. Counts: Open Critical 0, High 1 (REV-0018), Medium 5 (REV-0015, REV-0016, REV-0017, REV-0019, REV-0020), Low 0; Fixed Pending Review 8; Verified Fixed 6. Continue with the next stable implementation checkpoint and verify the CI test wiring if it changes.

## M01 Page ACL Projection Recheck — 2026-12-03

- Rechecked current HEAD `d17dd73d933f0cd5d4578ef77462c2096aca5aee` against BRD section 9.5 and AC-46. Migration 0175's `read_photobook` enforces the Book read/Editor gate, then aggregates all `m01.pages` rows and their `content` without a per-Page authorization predicate (`:139-154`). The current M01 source has no Page privacy override command, so this review did not claim a presently reproducible private-Page exploit or add a duplicate finding; REV-0018 now records the missing Page-level filtering requirement for the forthcoming Reader projection.
- Counts remain Open Critical 0, High 1 (REV-0018), Medium 5 (REV-0015, REV-0016, REV-0017, REV-0019, REV-0020), Low 0; Fixed Pending Review 8; Verified Fixed 6. No source, migration, database, or Docker volume was changed; continue static review until a newer committed checkpoint appears.
