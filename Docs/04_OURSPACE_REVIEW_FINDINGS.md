# OUR SPACE — INDEPENDENT REVIEW FINDINGS

## Review Overview

- Last reviewed commit: `1768f4e18ebd7d1946acdf1a61e9840d2e6bf3af` (`docs: record publish guard verification`)
- Last review timestamp: 2026-12-08 21:58 (Asia/Saigon)
- Current stage: Stage 05 — M01 Photobook; M02 export reconciliation continues
- Overall assessment: One Medium finding remains open: switching Pages can discard an unsaved Advanced Editor canvas draft. Four findings are fixed pending production evidence; twenty-eight are verified fixed. REV-0015 has an hourly GitHub Actions cleanup workflow prepared and disabled by default; production secrets, schedule activation, and live monitoring/retry evidence remain outstanding. REV-0004 production bucket provisioning, REV-0007 production worker supervision, and REV-0008 managed runtime memory/concurrency policy also remain deployment evidence gaps. REV-0029's audience ACL, REV-0030's Diary pagination, REV-0031's current-Page template preview/replacement/recovery, and REV-0032's bounded HEIC processing were verified with code and regression coverage. M01 P0 and the full project remain incomplete.
- Open Critical: 0
- Open High: 0
- Open Medium: 1 (REV-0033)
- Open Low: 0
- Fixed Pending Review: 4
- Verified Fixed: 28

## Fix Verification Update — 2026-12-08 (REV-0032)

- REV-0032 is `VERIFIED_FIXED`: HEIC decoding, pixel display, and PNG conversion now run in a dedicated Node worker thread. The caller enforces one deadline including decoder-queue wait and terminates the worker when the deadline expires, so synchronous WASM work cannot block the application event loop past the configured limit.
- Added stalled-worker regressions that assert timeout rejection, worker termination, and conversion to `InvalidMediaError`. The focused HEIC suite passed 7/7 including successful decode of the real fixture; `npm run typecheck`, targeted ESLint, and `npm run build` passed.
- Current finding counts: Open Critical 0; Open High 0; Open Medium 1 (REV-0033); Open Low 0; Fixed Pending Review 4 (REV-0004, REV-0007, REV-0008, REV-0015); Verified Fixed 28.
- Production evidence for the four pending findings is still outstanding; no production deployment or production credentials were available in this workspace.

## CI/CD Recheck — 2026-12-08

- GitHub Actions Quality gates run 622 failed at `npm run test:db`; lint, typecheck, unit tests, repository audit, dependency audit, production build, and E2E passed before that step. Four SQL integration cases failed because migration 0227 rejected mutable permission-flag updates on active resource grants.
- The fix is additive migration `0228_m10_allow_active_grant_permission_updates.sql`, preserving the applied 0227 checksum while allowing active permission updates and still preventing revoked grants from being reopened. Local `npm run test:db` then passed 92/92.
- Commit `3d78de4ddf83764ba601a4bb684e68b4ee917093` is pushed to `origin/master`. GitHub Actions Quality gates run 48034832202 completed successfully; all 35 steps passed, including the database regression that failed on the preceding commit. The M02 cleanup workflow remains intentionally gated by its production enable variable and secrets.

## Fix Verification Update — 2026-12-08

- REV-0029 and REV-0030 are `VERIFIED_FIXED` after `npm run test:db` passed 91/91 against fresh randomized databases. New acceptance tests prove Diary snapshot audience ACL enforcement and complete cursor pagination over 205 entries.
- REV-0031 is `VERIFIED_FIXED`: current-Page preview/replacement/recovery are implemented, `npm run build` and `npm run typecheck` pass, the focused fresh-database template replacement/recovery regression passes, and authenticated desktop/mobile E2E passed 2/2. E2E used an isolated database with the current migrations because `npm run db:migrate` reports a pre-existing checksum mismatch for `0161_m02_media_export_requests.sql` in the default local database.
- REV-0015 is now `FIXED_PENDING_REVIEW`: `.github/workflows/media-export-cleanup.yml` prepares an hourly schedule, prevents overlapping runs, uses read-only checkout, passes production credentials through GitHub secrets, and relies on the cleanup runner's bounded batches, leases, retryable failures and non-zero job result. The workflow is disabled until `M02_EXPORT_CLEANUP_ENABLED=true`; production credentials, schedule activation, and runtime monitoring/retry verification remain required.
- Current finding counts: Open Critical 0; Open High 0; Open Medium 1 (REV-0032); Open Low 0; Fixed Pending Review 4 (REV-0004, REV-0007, REV-0008, REV-0015); Verified Fixed 27.
- M01 P0 and the overall project remain incomplete. No production deployment was performed.

## Review Coverage

- Workspace: `D:\MinhQuun\Tmp\OurSpace`; branch: `master`; `REVIEW_HEAD` is the committed target below. At final reconciliation, user-owned edits to `e2e/photobook-ui.spec.ts` and the Advanced Editor TSX/CSS, plus untracked Knowns task `OS-RZCM4P`, were preserved and excluded from commit coverage. This review changed only this Findings file.
- `REVIEW_BASE`: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e` (last fully reviewed commit).
- `REVIEW_HEAD`: `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5` (`master`, confirmed at final reconciliation; user-owned working-tree edits remain outside this committed range).
- `REVIEW_RANGE`: all 109 commits in `6beebc8..cef949b`, checked in chronological batches and reconciled with the exact Git range. No merge commits occurred in the range. The full hash ledger and findings from this review are recorded under “Incremental Review — 2026-12-08” below the historical checkpoints.
- Cumulative review: `git diff 6beebc8..cef949b` covers 462 paths (24,743 insertions, 1,883 deletions), including 31 committed migrations. Reconciled the changed endpoint/module layout, permission paths, M02 usage links, M05 event handling, M01 Diary and Photobook flows, template catalog/editor state, and cross-commit migrations against the new commit diffs. `git diff --check 6beebc8..cef949b` reports only generated Knowns task files with a blank line at EOF; no product-source whitespace issue was reported.
- Review completion applies to the committed target above. The untracked Knowns task files present at review time were not included. Findings remain tracked by status; M01 P0 and the full project remain incomplete. No tests or database operations were run by this reviewer; verification claims were checked against the committed Build Report and test code, not rerun.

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
- Evidence: The worker uses exact-match idempotent completion, keeping the same expiry across retries. `npm run test:m02:artifact-live` passed 3/3 and includes a real PostgreSQL worker path that commits completion, loses the response, retries the same arguments, then confirms the artifact remains readable. The test exercises the private Storage object and real completion function together.
- Actual behavior: When the completion transaction commits but its response is lost, retrying the exact completion succeeds and the worker retains the referenced object; the completed artifact remains readable.
- Expected behavior: An ambiguous completion result must not delete an object that may already be referenced by a committed completed job. Reconcile the job/artifact state or use an idempotent finalization and cleanup protocol before removal.
- Reproduction steps: Run `npm run test:m02:artifact-live`; its response-loss case commits through the live database, injects one lost response, retries, and reads the retained artifact.
- Impact: The ambiguous response can no longer cause cleanup of an artifact already referenced by a committed completed job.
- Recommended fix: None required by current evidence; retain exact-match idempotency and the response-loss regression.
- Verification criteria: **Met.** The live PostgreSQL/Storage worker regression verifies commit, response loss, exact retry, and readable artifact retention.
- First detected commit: Worktree based on `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe` (finding is in uncommitted changes)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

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
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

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
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0004 — Production export bucket provisioning is not verified

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: AC-M02-54, AC-M02-56
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `scripts/local_storage.py`, `Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md`
- Evidence: The worker writes artifacts to bucket `media-exports`; `scripts/local_storage.py` provisions both `media` and `media-exports` using `provision_private_bucket`. `integration/storage.test.ts` includes a private bucket write/integrity-read/delete case, and the Build Report records `npm run test:storage` passing 6/6. This review could not rerun that service test because Docker Engine access is denied. Production bucket provisioning is not evidenced.
- Actual behavior: The local bootstrap provisions the required bucket, and the Build Report reports a passing isolated Storage write/read/delete check. Production environments without separate bucket setup remain unverified.
- Expected behavior: Provision and verify the private export bucket before the worker accepts jobs, including in the standard local bootstrap and the deployment setup path.
- Reproduction steps: Start a fresh isolated Storage instance with `python scripts/local_storage.py start`, inspect that both `media` and `media-exports` are private, then write/read/remove a test artifact from `media-exports`. The Build Report records this isolated test passing; verify the equivalent production bucket provisioning before enabling exports there.
- Impact: The local bootstrap is covered, but any deployed environment that lacks a private `media-exports` bucket will fail artifact writes and cannot complete exports.
- Recommended fix: Follow the private bucket provisioning and synthetic write/read/delete step in `Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md`, then record the production check before enabling the worker.
- Verification criteria: A fresh local Storage setup and deployment setup both expose `media-exports` as private, and an integration check successfully writes, reads, and removes an export artifact there.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0005 — Worker lease can expire during a valid export

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 1 (durable claims without double processing)
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/modules/media-library/media/export-worker.server.ts`, `src/modules/media-library/media/export-finalization.ts`, `src/modules/media-library/media/export-finalization.test.ts`, `db/migrations/0163_m02_media_export_worker_leases.sql`, `db/migrations/0164_m02_media_export_artifacts.sql`, `db/migrations/0193_m02_stale_export_artifact_cleanup.sql`, `scripts/provision_runtime.py`, `scripts/integration_db.py`
- Evidence: Migration 0193 adds a security-definer RPC that queues an uploaded object only when no committed artifact or library checkpoint references it. Both export worker paths use it after losing their lease; the cleanup worker claims and rechecks the object before finishing deletion. The worker/finalization Vitest suites passed 14/14. On 2026-12-05 the full PostgreSQL migration suite passed 77/77 against fresh randomized databases, including the stale-upload lease-reclaim and fenced-cleanup regression. A prior run exposed only a test teardown issue; its cleanup now drops the test role after the test database is removed, and the full suite passes.
- Actual behavior: The worker renews its 120-second lease during processing and immediately before upload. If the lease is replaced while an upload is in flight, the old completion is denied and its unreferenced object is queued for the existing bounded cleanup path. Objects already committed to an artifact or library checkpoint cannot be queued.
- Expected behavior: Keep ownership valid for the full processing lifecycle, and prevent stale workers from performing artifact writes after lease loss. Any abandoned object must be safely reconciled or removed without deleting a committed artifact.
- Reproduction steps: Use a database-backed worker test with a delayed final packaging/upload phase. Verify progress renews the lease and a second worker cannot reclaim the job before the first worker completes or loses its fence.
- Impact: Long-running exports may be processed more than once, waste Storage and worker resources, and leave unreferenced private objects that accumulate.
- Recommended fix: None required by the current evidence; retain the delayed-worker fencing and orphan-cleanup regressions.
- Verification criteria: **Met.** The database regression verifies lease renewal, no reclaim while the refreshed lease is active, reclaim after expiration, rejection of the stale completion, and bounded cleanup of the resulting uncommitted object.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0006 — Artifact delivery lacks full execution-time ACL E2E verification

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 3 (current ACL check before artifact download)
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/app/api/media/export/[jobId]/route.ts`, `src/server/media-export-artifact-http.server.ts`, `src/server/media-export-artifact-runtime.server.ts`, `src/modules/m02/media/export-artifact.server.ts`, `db/migrations/0164_m02_media_export_artifacts.sql`
- Evidence: Reran `npm run test:m02:artifact-live` (3/3) against live PostgreSQL, private Storage, the real worker, two accounts/sessions, and authenticated artifact HTTP. Owner and authorized partner downloads succeed; the live revocation-during-Storage-verification case returns no artifact bytes. HTTP/service boundary tests passed 6/6 and cover cross-site, unauthenticated, revoked, and expired/null artifact denial.
- Actual behavior: Artifact delivery checks the current actor's ACL before and after Storage verification and releases bytes only when the second check still authorizes access.
- Expected behavior: An authenticated download request must recheck the requesting actor's current permissions at delivery time and release artifact bytes only after that check succeeds.
- Reproduction steps: Run `npm run test:m02:artifact-live` and `npx vitest run --config vitest.config.mjs src/server/media-export-artifact-http.test.ts src/modules/media-library/media/export-artifact.test.ts`.
- Impact: Current ACL revocation is enforced at byte-delivery time, including revocation during Storage I/O.
- Recommended fix: None required by current evidence; retain the live revoke-race and request-boundary regressions.
- Verification criteria: **Met.** Owner and authorized partner delivery succeed; revoked access releases no bytes; invalid, expired/null, unauthenticated, and cross-origin requests are denied.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0007 — Export worker runner is not wired into a managed runtime

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 1 (durable worker claims)
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `src/server/media-export-worker-runtime.server.ts`, `src/server/media-export-worker-http.server.ts`, `src/app/api/internal/media-export/worker/route.ts`, `scripts/media_export_worker.py`, `package.json`, `.env.example`, `compose.yaml`, `Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md`
- Evidence: `compose.yaml` now defines a local worker service using `scripts/media_export_worker.py` with restart supervision; `package.json` also retains the standalone `worker:media-export` command. The Build Report records a supervised local worker check. No production scheduler or managed worker deployment is present in the checked-in runtime config, and no production execution was verified.
- Actual behavior: The checked-in local Compose runtime now starts and restarts the worker. Production deployment still needs an independently configured worker/scheduler.
- Expected behavior: The application or deployment must start a durable background worker that polls/claims jobs and continues processing independently of user requests.
- Reproduction steps: Start the documented local Compose runtime and verify it starts/restarts the worker and advances a queued job. Inspect the production deployment configuration for an equivalent supervised process; none is currently checked in.
- Impact: The local development runtime is covered; deployments without an external scheduler or managed worker will leave jobs queued.
- Recommended fix: Follow the single-replica managed worker setup and restart/claim checks in `Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md`; verify health monitoring and token rotation in the selected host.
- Verification criteria: Start the documented runtime stack, enqueue a job, and verify the configured worker claims and processes it without an ad hoc manual invocation; include a restart/retry test.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0008 — Export buffering can multiply peak memory use

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-DXYG05 (child of OS-XH806W)
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: OS-XH806W AC 1 (bounded worker processing)
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `src/modules/m02/media/zip-archive.ts`, `src/server/private-storage.server.ts`, `src/server/media-export-artifact-http.server.ts`, `src/modules/m02/media/export-worker.test.ts`, `src/modules/m02/media/zip-archive.test.ts`, `src/server/private-storage.test.ts`, `integration/storage.test.ts`
- Evidence: Commit `a229663820c35da749476c38067efa2264d646f1` replaces worker ZIP concatenation with `createStoredZipStream`, which computes ZIP metadata without copying payload buffers and emits media in chunks no larger than 64 KiB. The worker now validates source objects in a first streaming pass and reopens each checked stream for ZIP output, avoiding retained full-object media buffers. `PrivateStorage.writeStream` sends a known `Content-Length`, hashes the outgoing stream, and verifies Storage read-back by consuming and discarding chunks. `MediaExportArtifactService` verifies bytes and rechecks artifact authorization/expiry before returning a second integrity-checked stream to the HTTP response. Unit tests compare streamed ZIP bytes with the legacy builder and assert 64 KiB maximum chunks for ZIP, upload, and download. Rechecked `npm run test:storage` (6/6) and `npm run test:m02:rss` (2/2) against current local Storage; the supported artifact cap remains 524,288,000 bytes.
- Actual behavior: The current-source single-worker local Storage path measured 134.1 MiB peak RSS (69.6 MiB increase) across source streaming, ZIP creation, Storage write/read-back, and artifact delivery. The two-worker run measured 134.3 MiB peak RSS, 1.8 MiB above that process's warmed baseline, across 1,044,381,696 aggregate source bytes; the test uses a synthetic DB/ACL projection. Local measurements do not determine production memory headroom. The local Compose profile defines one worker service with restart behavior but no memory or replica limit, and no production worker concurrency policy is checked in.
- Expected behavior: Enforce resource bounds that reflect peak memory across source reads, archive assembly, upload verification, and download delivery, rather than bounding only the final archive size.
- Reproduction steps: Run `npm test -- --run src/modules/m02/media/zip-archive.test.ts src/modules/m02/media/export-worker.test.ts src/server/private-storage.test.ts src/server/media-export-artifact-http.test.ts src/modules/m02/media/export-artifact.test.ts` and `npm run test:storage`. Both suites pass. The Build Report records the live maximum-size Storage path and a later streaming implementation; independently verify current-source measurements and establish the deployed concurrency policy.
- Impact: The retained full-source-buffer amplification is addressed, and current local Storage measurements now cover one and two concurrent workers. Production runtime headroom and its worker-count limit still need validation.
- Recommended fix: Preserve streaming and current authorization/integrity checks. Follow the target-specific RSS and single-worker guidance in `Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md`; independently rerun the maximum-size measurement on the selected runtime before increasing concurrency, without changing approved product export scope or adding an unapproved quota.
- Verification criteria: Unit and local Storage integration tests prove byte-for-byte ZIP equivalence, <=64 KiB ZIP/Storage chunks, exact Content-Length and hash verification, and streaming response bytes. Current-source one-worker and two-worker live local Storage RSS runs have been independently repeated. **Local implementation criteria met.** Production authorization/runtime applicability and a managed runtime concurrency/memory limit remain outstanding, so the finding stays pending production review.
- Remediation status: Knowns task OS-DXYG05 remains in review. Current local source streaming and live Storage RSS checks passed; production authorization/runtime applicability and concurrency/memory policy remain outstanding.
- First detected commit: Worktree based on `f7e73d8086800582d853e2f83b47dcd15fce274b` (finding is in uncommitted changes)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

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
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

- Follow-up live verification after commit `3fae92f`: the UI E2E called authenticated `GET /api/media/export` against the built local application and PostgreSQL, verified HTTP 200 and `{jobs: []}`, and then passed the four desktop/mobile interaction cases. Migration 0165 was applied through the checksum-aware runner; the pre-existing 0161 history row was not changed. This directly meets REV-0009's endpoint check.

### REV-0010 — Export cancellation path needs race verification

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: Export Job states; OS-XH806W AC 1 (durable job lifecycle)
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M02_MEDIA_LIBRARY_BRD_V1.0.md`, `db/migrations/0161_m02_media_export_requests.sql`, `db/migrations/0163_m02_media_export_worker_leases.sql`, `db/migrations/0164_m02_media_export_artifacts.sql`, `db/migrations/0166_m02_media_export_cancellation.sql`, `src/app/api/media/export/[jobId]/cancel/route.ts`, `src/server/media-export-cancel-http.server.ts`, `src/modules/m02/media/service.server.ts`, `src/modules/m02/media/export-worker.server.ts`, `src/modules/m02/media/export-finalization.ts`, `src/app/media/export-jobs.tsx`
- Evidence: Reran the PostgreSQL cancellation fencing test and `npm run test:m02:artifact-live` (3/3), which coordinates cancellation after real artifact upload and exercises both cancellation-wins and completion-wins orderings. `npm run test:m02:storage-race` also passed 2/2.
- Actual behavior: Cancellation after upload removes only the unreferenced export artifact while preserving source media; if completion wins, the completed artifact remains deliverable. The database row lock fences both outcomes.
- Expected behavior: Provide a current-actor-authorized cancellation operation for eligible export jobs, with a transactional race boundary against completion so a cancelled job cannot publish or deliver an artifact.
- Reproduction steps: Run `npm run test:m02:artifact-live` and the named cancellation PostgreSQL regression, then `npm run test:m02:storage-race`.
- Impact: Owner authorization, completion fencing, artifact cleanup, source preservation, and both upload/cancel orderings are covered by live regression evidence.
- Recommended fix: None required by current evidence; keep the row-lock boundary and guarded orphan deletion.
- Verification criteria: **Met.** The database and live Storage regressions cover owner scope, race winners, no bytes for cancelled work, cleanup, and source preservation.
- First detected commit: Worktree based on `7ad6e76db6c03c9d8c3e160961534a63beaa05a2` (finding is in uncommitted changes)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e` (live DB/Storage race evidence reconciled; independent reproduction remains pending)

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
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e` (CI run 47044038817 completed successfully)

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
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`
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
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`
- Verification: GitHub Actions run `47044038817` on this HEAD; PostgreSQL integration and Vitest steps succeeded.

### REV-0014 — Expired export jobs remain marked ready

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export Job states)
- Related Decision / AC: D14; M02 BRD section 13.2 export lifecycle
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0170_m02_media_export_expiry_status.sql`, `src/modules/m02/media/service.server.ts`, `src/app/media/export-jobs.tsx`, `src/server/media-export-artifact-http.server.ts`
- Original evidence (before remediation): BRD section 13.2 requires the export job lifecycle to convey `Expired` (state names may change, but the meaning must remain; line 713). Worker finalization gives artifacts a 24-hour lifetime (`export-worker.server.ts:147`). The artifact lookup filters out rows whose expiry has passed (`0164_m02_media_export_artifacts.sql:172`), while the progress listing returns stored status/counts and no expiry field (`0165_m02_media_export_progress_listing.sql:2-18`; `service.server.ts:187-214`). The UI status union has no expired state and continues to show the download link for every `completed` job (`export-jobs.tsx:6-23,139-143`).
- Current implementation evidence: Migration 0170 adds expiry to actor-scoped progress and returns an effective `expired` state for a completed artifact that is missing or expired; the UI labels it and hides its download action. The desktop/mobile UI E2E passed 4/4. The live PostgreSQL/Storage artifact test now also expires the completed artifact, reads the actual authenticated `/api/media/export` projection and verifies `expired`, then calls the authenticated artifact endpoint and verifies 404 with no bytes. The same run first proves that the unexpired artifact is downloadable.
- Actual behavior: Completed artifacts remain downloadable while valid. Once expired, the actual actor-scoped HTTP listing reports `expired`; the UI label is visible without a download link, and the artifact endpoint releases no bytes.
- Expected behavior: Expiration must be reflected in the job listing and UI so the user can distinguish a ready artifact from an expired one; the expired artifact must remain unavailable for download.
- Reproduction steps: Run `npm run test:m02:artifact-live` and `npx playwright test --config playwright.media.config.ts e2e/media-export-jobs-ui.spec.ts`. The live test uses a synthetic disposable job and removes its DB rows and Storage objects in cleanup.
- Impact: Users see accurate expiry status, and expired bytes cannot be downloaded.
- Recommended fix: None required by current evidence; preserve the actor-scoped expiry projection, UI state, and server-side expiry/ACL checks.
- Verification criteria: **Met.** Live PostgreSQL/API/Storage coverage verifies valid delivery, effective `expired` listing, and no artifact bytes after expiry. Desktop/mobile UI E2E verifies the expired label and absence of the download action.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0015 — Expired M02 export cleanup is not scheduled

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: D14; M02 BRD section 13.2 export lifecycle and privacy rules
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `.github/workflows/media-export-cleanup.yml`, `db/migrations/0173_m02_expired_export_artifact_cleanup.sql`, `db/migrations/0183_m02_failed_library_part_cleanup.sql`, `db/migrations/0190_m02_export_cleanup_runner_permissions.sql`, `db/migrations/0193_m02_stale_export_artifact_cleanup.sql`, `scripts/cleanup_media_exports.py`, `scripts/media_export_cleanup_worker.mjs`, `scripts/provision_runtime.py`, `package.json`
- Evidence: M02 artifacts have a 24-hour expiry and expired downloads are rejected. Migrations 0173 and 0183 provide bounded leased cleanup; the Node runner deletes Storage objects before acknowledging rows, retries missing objects, releases leases on Storage errors, and exits non-zero when failures remain. Migrations 0190/0193 and `scripts/provision_runtime.py` grant cleanup RPCs to `ourspace_runtime`. The new hourly GitHub Actions workflow serializes runs, bounds execution time, and remains disabled until `M02_EXPORT_CLEANUP_ENABLED` is true. It reads `M02_EXPORT_DATABASE_URL`, `M02_EXPORT_STORAGE_URL`, and `M02_EXPORT_STORAGE_SERVER_TOKEN` from repository secrets and exposes failures through the Actions job result and logs.
- Actual behavior: The scheduled workflow is prepared but inactive by default. Expired artifacts remain until production secrets are configured, the schedule is enabled, and a scheduled run invokes cleanup.
- Expected behavior: Expired M02 ZIP objects and their artifact records are removed through a bounded, failure-safe maintenance path that retains active artifacts and the export job's lifecycle history.
- Reproduction steps: Inspect `.github/workflows/media-export-cleanup.yml`; with `M02_EXPORT_CLEANUP_ENABLED` unset or false, the scheduled job is skipped and an expired artifact remains until another operator invokes cleanup.
- Impact: Without a recurring production invocation, exported copies remain stored beyond their advertised 24-hour availability and private Storage usage grows without bound.
- Recommended fix: Configure the documented repository variable and three GitHub secrets, verify production migrations and runtime grants, enable the schedule, and observe a successful cleanup plus a retryable failure run.
- Verification criteria: **Pending production review.** Enable and run the workflow against production; verify bounded cleanup, failure alert/retry, and retention of active artifacts, source media, and export job history before marking verified.
- First detected commit: Worktree based on `1c5e96912667bf55f0a11a4040ce672e7b3f3ea0`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0016 — Photobook create UI silently limits text fields

- Stage: Stage 05
- Module: M01 Photobook — Create
- Related Task: OS-RSDNDV (child of OS-MM79TK)
- Related BRD: M01 Photobook & Diary BRD, section 4.2; approved Master Spec, section 4.2 and PB-02
- Related Decision / AC: M01 AC-01 and AC-68
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/app/photobooks/photobook-library.tsx`, `src/modules/m01/photobook/service.server.ts`, `db/migrations/0175_m01_photobook_private_create.sql`, `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md`
- Evidence: The approved field policy requires a non-empty safe title and optional safe description, but says concrete text limits belong in shared UX/operations policy and must not silently reject valid content (`Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md:263-275`). Current Create UI no longer sets `maxLength` on either field. Service validation and migration 0175 have no corresponding character caps. The E2E asserts both DOM `maxLength` values are `-1`, submits a title over 120 characters and a description over 2,000 characters, then asserts the full values persisted in PostgreSQL. GitHub run `47290330129` for `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` completed successfully; its `Run Photobook privacy and responsive E2E` step passed. Current local lint, typecheck, unit, requirements, and production build checks also pass. Verification criteria are met.
- Actual behavior: The browser accepts the long title and description tested; the HTTP service and database do not impose the former UI-only limits.
- Expected behavior: Use a documented, approved limit consistently across UI, service, and database with clear pre-submit guidance; until such a limit is approved, do not silently constrain these fields in the browser.
- Reproduction steps: Run `e2e/photobook-ui.spec.ts` in the desktop/mobile Photobook Playwright projects. It verifies both inputs have no DOM length cap and that values longer than 120/2,000 characters persist intact through PostgreSQL.
- Impact: The former UI-only cap rejected content not limited by the approved spec; the regression now covers the aligned UI, service, and database behavior.
- Recommended fix: None required by current evidence; retain the no-cap UI and long-text persistence regression unless an approved shared limit is adopted.
- Verification criteria: **Met.** The successful Photobook E2E verifies uncapped inputs and persisted long values; current service validation and migration 0175 impose no conflicting character cap.
- First detected commit: `36b5db4410f5e8c6f38ef4e34716d9caff668b4e`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0017 — Failed library-part checkpoint can orphan an uploaded ZIP

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-VYRWHC (child of OS-XH806W)
- Related BRD: M02 BRD, section 13.2 (Export lifecycle and authorized full-library export)
- Related Decision / AC: D14; OS-XH806W AC 1 and AC 3 (durable processing and current authorization)
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `db/migrations/0183_m02_failed_library_part_cleanup.sql`, `scripts/cleanup_media_exports.py`, `scripts/test_cleanup_media_exports.py`, `scripts/integration_db.py`
- Evidence: Migration 0183 adds `fail_media_export_library_part`, which fences terminalization and cleanup queueing by the last lease token, marks rejected library exports failed, and queues an uploaded object only if no artifact or part checkpoint references it. The worker retries ambiguous checkpoint results before queueing. `test_m02_failed_library_part_is_terminal_and_orphan_cleanup_is_fenced` covers rejection after permission revocation, terminal job state, cleanup receipt for the unreferenced object, retention of an already committed part, and normal cancellation cleanup. Worker and Python cleanup regressions cover the lost-response retry, bounded deletion, and Storage-failure lease release. GitHub Quality run `47290330129` for `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` passed `npm test`, `npm run test:requirements`, and the full `npm run test:db` suite. Verification criteria are met.
- Actual behavior: A rejected library-part checkpoint can mark the job failed and durably track an unreferenced uploaded ZIP for cleanup. The cleanup runner is a local operator script with no production schedule configured, so queued objects may remain until that runner is operated.
- Expected behavior: A failed library-part checkpoint must resolve the job/lease safely and remove an unreferenced uploaded object, while preserving any object whose checkpoint committed despite a lost response.
- Reproduction steps: In an isolated integration fixture, let the worker upload a library part, revoke download permission before `complete_media_export_library_part`, and observe the checkpoint fail. Assert the object is removed or durably tracked for cleanup, the job does not remain processing until lease expiry, and a committed part is never removed on a lost response.
- Actual behavior: Rejected library parts terminalize the job and queue only an unreferenced object. Committed parts and normal cancellation cleanup remain intact; the Storage runner can retry failed deletions.
- Impact: The former path could leave uploaded ZIP bytes without durable cleanup tracking; regression coverage now protects the failed-checkpoint path.
- Recommended fix: None required in the committed worker path; retain the lease-fenced durable cleanup queue and worker/database/Storage regression. Configure an operator schedule if automatic cleanup is required.
- Verification criteria: **Met.** The passing CI database, worker, and cleanup suites cover rejection/terminalization, referenced-object retention, cancellation cleanup, and retry behavior.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0018 — Published Photobooks are unreadable to Viewers

- Stage: Stage 05
- Module: M01 Photobook — Reader and access projection
- Related Task: OS-RSDNDV; follow-on Published Reader implementation
- Related BRD: M01 Photobook & Diary BRD, sections 3.2, 5.3, and 5.4
- Related Decision / AC: D06, D07; M01 AC-03 (authorized Book/Page reads)
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0177_m01_published_reader.sql`, `src/modules/photobooks/service.server.ts`, `src/server/photobook-http.server.ts`, `scripts/integration_db.py`, `e2e/photobook-ui.spec.ts`
- Evidence: Viewer/Commenter roles read the stored Published snapshot while Owner/Editor roles read the current Draft. The database regression and successful Photobook privacy E2E verify published-only visibility and grant revocation. The latest focused PostgreSQL regression also confirms the same Viewer snapshot remains unchanged through draft Page deletion and restore.
- Actual behavior: Authorized Viewers/Commenters can list and read the Published snapshot; subsequent Draft edits are hidden from them, and revoked grants no longer return the Book.
- Expected behavior: Owners/Editors can access authorized Draft content; Viewers/Commenters can list and read only the stable Published snapshot, and must not see Draft content or pages private to them.
- Reproduction steps: Run the M01 Published Reader database and privacy E2E regressions, including the focused snapshot/revocation case described in the latest verification addendum.
- Impact: The previously missing Published Reader is implemented and the authorized snapshot path is covered.
- Recommended fix: None required by current evidence; preserve the publication-aware read projection and privacy tests.
- Verification criteria: **Met.** Viewers/Commenters read the immutable Published snapshot, Draft content stays hidden, and revoked grants deny access without private metadata.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0019 — Whitespace-only Photobook title has no validation feedback

- Stage: Stage 05
- Module: M01 Photobook — Create UI
- Related Task: OS-RSDNDV
- Related BRD: M01 Photobook & Diary BRD, section 13.2 (Photobook Management)
- Related Decision / AC: M01 AC-02
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/app/photobooks/photobook-library.tsx`
- Evidence: Approved AC-02 requires a whitespace-only title to be rejected with clear validation (`OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md:1242`). Current `photobook-library.tsx` sets `titleError` when trimmed title is empty, associates it with the input through `aria-describedby` and `aria-invalid`, renders it as `role="alert"`, clears the message on valid input, and prevents a POST in `createBook`. The Photobook E2E asserts whitespace causes zero create requests, displays the accessible error, clears the message for a valid title, and creates the Book. GitHub run `47290330129` for `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` completed successfully; its `Run Photobook privacy and responsive E2E` step passed. Verification criteria are met.
- Actual behavior: Whitespace-only input is rejected with an accessible message; valid input clears the error and can be submitted.
- Expected behavior: A whitespace-only title must not create a Book, and the form must clearly tell the user to enter a non-blank title.
- Reproduction steps: Run the Photobook creation E2E. It enters whitespace, verifies the accessible alert and zero POSTs, then enters a valid title, confirms the alert clears, and verifies creation succeeds.
- Impact: The former form gave no explanation for whitespace-only input; the accessible validation now meets the approved AC-02 behavior.
- Recommended fix: None required by current evidence; retain the accessible validation and regression coverage.
- Verification criteria: **Met.** The successful Photobook E2E covers the whitespace rejection, accessible feedback, error clearing, and successful valid submission.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0020 — Photobook privacy E2E is not run in CI

- Stage: Stage 05
- Module: M01 Photobook — Library/create/open integration
- Related Task: OS-RSDNDV
- Related BRD: M01 Photobook & Diary BRD, sections 5.3–5.4 and 13.5
- Related Decision / AC: M01 AC-41, AC-45; OS-RSDNDV acceptance criterion 5
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `.github/workflows/quality.yml`, `playwright.config.ts`, `playwright.media.config.ts`, `e2e/photobook-ui.spec.ts`
- Evidence: `.github/workflows/quality.yml` runs a dedicated probe with `OURSPACE_CI_FAILURE_PROBE=1`, requires Playwright to emit `CI_FAILURE_PROBE_ASSERTION_REACHED`, and fails the step if the runner exits successfully or never reaches the assertion. Quality gates run `47453909872` on commit `5bccf7a17cc3cab028bc43b54b4c3c7cc4ce4a9b` passed both this deliberate-failure guard and the required Photobook privacy/responsive E2E step across desktop and mobile.
- Actual behavior: The deliberately failing assertion reached the probe, the guard passed by observing the expected non-zero Playwright exit, and the normal desktop/mobile Photobook E2E passed in the same CI run.
- Expected behavior: The M01 two-account browser regression should run in CI against a disposable authenticated database environment, including both desktop and mobile projects.
- Reproduction steps: Run the Photobook failure probe with `OURSPACE_CI_FAILURE_PROBE=1` and the media Playwright config. Confirm that its named assertion is reached and Playwright exits non-zero. Then inspect the regular workflow E2E step, which runs the same spec without `continue-on-error`.
- Impact: Later changes can regress the M01 privacy boundary, persistence, or responsive flow without failing the required quality gates.
- Recommended fix: None required by current evidence; retain the guarded failure probe and required desktop/mobile E2E steps.
- Verification criteria: **Met.** Quality gates run 47453909872 successfully executed the deliberate-failure probe and Photobook desktop/mobile E2E on the pushed commit.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0021 — Soft-deleting a Page changes an existing Published snapshot

- Stage: Stage 05
- Module: M01 Photobook — Published Reader and Page lifecycle
- Related Task: OS-P6KX1A; Page recovery implementation
- Related BRD: M01 Photobook & Diary BRD, sections 5.3, 5.4, and 5.7
- Related Decision / AC: BR-PB-013; AC-12; Master Spec §§5.3 and 5.7
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0184_m01_photobook_page_recovery.sql`, `db/migrations/0185_m01_photobook_page_reorder.sql`
- Evidence: The approved M01 BRD defines Published as an immutable Publication (`:273`), says edits after Publish create a Revision Draft without modifying Published (`:1120`), and requires a Published reader to show the selected Publication rather than a newer Draft (`:1252`). Migration 0184 implements recoverable Page deletion by setting the live Page resource's `deleted_at` (`:115`) and changing the Book to `draft` (`:121`). The final `read_photobook` projection in migration 0185 serializes the saved `publication.pages` but joins each snapshot Page back to live `m01.pages` and calls `can_read_photobook_page` (`:30-34`). Migration 0184 redefines that predicate to require `page_resource.deleted_at IS NULL` (`:22`).
- Original behavior before fix: After publishing a Book and granting Viewer access, soft-deleting a Page for the Revision Draft made that Page disappear from the existing Published Reader; restore made it visible again.
- Expected behavior: A recoverable Page deletion made after publication changes the editable Revision Draft but leaves the prior Published snapshot stable. Current access/privacy checks may still suppress content when a Page's permission is revoked, but draft soft-delete/restore must not silently rewrite the earlier publication.
- Reproduction steps: In an isolated database, create a multi-Page Book, publish it, grant another active account Viewer access, and read the Book as that Viewer. Soft-delete one Page through `delete_photobook_page` as the owner using the current Book/Page versions, then call `read_photobook` again. The publication metadata and ID remain, but the deleted Page is omitted. Restore that Page and read again; the Page reappears from the same publication snapshot.
- Impact: Viewers see the contents and page count of an already published edition change when an editor changes only the new Draft, undermining publication integrity and potentially removing a page without an explicit republish.
- Recommended fix: Separate published-snapshot rendering from draft Page lifecycle. Preserve the immutable publication's Page projection through soft deletion while continuing to enforce current access/visibility policy; add a regression that publishes, deletes/restores in Draft, and asserts the same Published Page snapshot remains stable.
- Verification criteria: **Met.** A focused PostgreSQL regression compares the same Viewer snapshot before and after draft Page delete/restore, then confirms private Page and Book-level revocation still suppress protected content.
- First detected commit: `04bde6971c3c4f54ba5c31fbd93091e0a77842f1` (`feat(m01): add recoverable photobook page deletion`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0022 — A restored Page cannot be deleted a second time

- Stage: Stage 05
- Module: M01 Photobook — Page recovery lifecycle
- Related Task: OS-P6KX1A; Page recovery implementation
- Related BRD: M01 Photobook & Diary BRD, section 5.7 (Page Manager)
- Related Decision / AC: BR-PB-013; page delete/restore lifecycle
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0184_m01_photobook_page_recovery.sql`, `scripts/integration_db.py`
- Evidence: A focused PostgreSQL regression now completes two delete/restore cycles on the same Page, checks separate recovery and audit records for both, and confirms restore is denied while the Page is active.
- Original behavior before fix: A second delete after restoring the Page failed because recovery history was keyed only by Page ID.
- Expected behavior: A Page can be deleted and restored repeatedly, with a distinct recovery event/history for each deletion or a safely reusable active recovery record.
- Reproduction steps: In an isolated database, create a Book with at least two active Pages. Delete one Page using current Book/Page versions, restore it using the resulting versions, then call `delete_photobook_page` again with a new command ID and current versions. The second call fails because `page_recoveries` already contains that `page_id`.
- Impact: A one-time restore permanently disables future deletion of that Page, breaking the Page Manager's reversible lifecycle and leaving the user without a supported way to remove it again.
- Recommended fix: Represent each deletion as a separate recovery event (for example, a generated recovery ID with an active-row uniqueness constraint) or safely reinitialize the existing row when starting a new deletion. Add a repeated delete/restore regression.
- Verification criteria: **Met.** The repeated-cycle regression verifies each recovery state and audit trail and denies restoring an active Page.
- First detected commit: `04bde6971c3c4f54ba5c31fbd93091e0a77842f1` (`feat(m01): add recoverable photobook page deletion`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0023 — A disconnected Editor can still publish a Photobook

- Stage: Stage 05
- Module: M01 Photobook — Publish authorization
- Related Task: OS-P6KX1A
- Related BRD: M01 Photobook & Diary BRD, sections 4.3 and 9.2
- Related Decision / AC: D07; Master Spec D34 (Disconnect ends new shared collaboration)
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0178_m01_photobook_publish_grants.sql`, `db/migrations/0028_couple_space_membership.sql`, `db/migrations/0037_disconnect_command.sql`
- Evidence: A focused PostgreSQL regression verifies an active separately-authorized Editor can publish, then freezes the Couple Space and verifies the Editor cannot publish and the owner cannot alter the publish grant; the owner can still publish an unrelated private Book.
- Original behavior before fix: Retained Editor grants could publish and be changed after the Couple Space froze.
- Expected behavior: Disconnect ends new shared collaboration. A frozen-space Editor must not create a new Published revision through a grant retained from the prior active relationship.
- Reproduction steps: In an isolated database, create a Book owned by A, grant B Editor plus `can_publish=true`, disconnect the Couple Space so its state becomes `frozen`, then as B call `publish_photobook` with a fresh command ID and the current Book version. The current function's grant/membership/account predicate still matches; verify that it creates a Publication instead of denying the write. Also verify the owner can still toggle B's publish grant through `set_photobook_publish_grant` while frozen.
- Impact: A former Partner can make a new public-facing edition of shared content after collaboration has been frozen, contrary to the Disconnect boundary.
- Recommended fix: Require an active Couple Space for Editor publishing and ensure the Book's shared write policy denies new publication after Disconnect; add a regression covering grant retention across disconnect/freeze.
- Verification criteria: **Met.** The database regression covers active and frozen Space states, grant changes, and the owner's unrelated private Book.
- First detected commit: `324c5afb50c744ab66a917b0b8562b8e710ab9eb` (`feat(m01): enforce separate editor publish grants`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0024 — Page reorder silently stops at 1,000 Pages

- Stage: Stage 05
- Module: M01 Photobook — Page Manager
- Related Task: OS-E6ZKM1; M01 Page reorder implementation
- Related BRD: M01 Photobook & Diary BRD, sections 4.2 and 5.7
- Related Decision / AC: BR-PB-007; AC-06
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/modules/photobooks/service.server.ts`, `db/migrations/0185_m01_photobook_page_reorder.sql`, `src/app/photobooks/photobook-detail.tsx`
- Evidence: A focused PostgreSQL regression bulk-creates a 1,001-Page Book, invokes the restricted reorder function, and verifies all Pages reorder successfully with dense positions. The service-side silent 1,000-Page cap was removed; the original migration checksum was preserved through a forward migration.
- Original behavior before fix: The client/service and SQL function rejected complete Page lists above 1,000.
- Expected behavior: Reorder remains available for valid Book sizes unless a shared, documented Page-count policy defines a limit and communicates it before users create content that cannot be reordered.
- Reproduction steps: In an isolated database, add 1,001 Pages using the supported Page creation command, then submit the complete current Page ID/version list to `reorder_photobook_pages`. The database and service reject the request because the array exceeds 1,000 entries.
- Impact: Users can create and retain a Book whose Pages can no longer be reordered, contrary to the Page Manager requirement and the approved no-silent-page-limit policy.
- Recommended fix: Remove the unapproved 1,000-Page cap or establish and document a shared limit with clear UI handling before the limit is reached; keep the client and SQL checks consistent.
- Verification criteria: **Met.** The 1,001-Page PostgreSQL regression verifies a full reorder succeeds and positions remain dense.
- First detected commit: `d8da504a4ef87cabf39aacc821c2eae7847b621d` (`feat(m01): reorder photobook pages`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0025 — Revoked collaborator continues receiving live Page updates

- Stage: Stage 05
- Module: M01 Photobook — Realtime Collaboration
- Related Task: OS-DYJP9S; realtime collaboration authorization
- Related BRD: M01 Photobook & Diary BRD, sections 8.1 and 13.5
- Related Decision / AC: BRD AC-44; realtime permission revocation requirement
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `scripts/photobook_collaboration_poc.mjs`, `db/migrations/0186_m01_collaboration_yjs_poc.sql`
- Evidence: `scripts/photobook_collaboration_poc.mjs` reauthorizes outgoing update recipients and closes connections whose grants/session are no longer valid. The named realtime integration regression passed and verifies an already-open revoked collaborator receives no subsequent protected Page update.
- Original behavior before fix: Inbound writes were denied after revocation, but a still-open socket could receive broadcasts.
- Expected behavior: Once Editor access or the underlying session is revoked, the existing collaboration connection must stop receiving protected Page updates as well as stop writing them.
- Reproduction steps: Open the same Draft Page in Owner and Editor browser sessions, confirm both are synchronized, revoke the Editor's resource grant while keeping both sockets open, then edit the Page as Owner. Observe whether the Editor's client receives the new value. The existing reauthorized-write check is not sufficient to cover this read-delivery path.
- Impact: A former collaborator can continue viewing live changes to Draft Page content after access has been revoked.
- Recommended fix: Reauthorize connected recipients before protected updates are delivered or actively close their document connections when their grant, Couple Space state, or session changes. Add a regression that revokes access while both sockets remain connected and asserts the revoked client receives no later Page content.
- Verification criteria: **Met.** The live WebSocket regression confirms an existing revoked recipient stops receiving protected updates; inbound authorization remains enforced.
- First detected commit: `68f07e07e20ca70b638b3a51e825733c5e3fc791` (`feat(m01): add durable realtime collaboration POC`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0026 — Editor can show Saved while a newer update is still pending

- Stage: Stage 05
- Module: M01 Photobook — Realtime Collaboration UI
- Related Task: OS-DYJP9S; realtime save-state verification
- Related BRD: M01 Photobook & Diary BRD, section 13.4
- Related Decision / AC: AC-37
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/app/photobooks/photobook-collaboration-editor.tsx`, `scripts/photobook_collaboration_poc.mjs`, `e2e/photobook-ui.spec.ts`
- Evidence: The editor hashes each local Yjs update and reconciles it with the matching `durable-update` acknowledgement; acknowledgements arriving before local hash calculation are buffered. Quality gates run `47453909872` on commit `5bccf7a17cc3cab028bc43b54b4c3c7cc4ce4a9b` passed the required Photobook privacy/responsive E2E step, which includes the two-session delayed-ACK regression: it holds the first ACK, persists a later title edit, releases only the earlier ACK, and asserts the editor remains `saving` until the later ACK is released.
- Actual behavior: The editor no longer treats an unrelated or earlier durable acknowledgement as confirmation for the latest local edit. Matching update hashes keep it in `saving` while any newer update remains unacknowledged.
- Expected behavior: Saved is shown only after the latest local update has received durable confirmation; pending or offline edits continue to show a non-Saved state.
- Reproduction steps: In a live collaboration session, produce two local updates in quick succession while delaying the first update's database acknowledgement. Confirm whether the first acknowledgement changes the status to Saved before the second update is durably stored.
- Impact: Users can navigate away after seeing Saved even though their latest text change has not yet been confirmed as durable.
- Recommended fix: None required by current evidence; retain hash-matched durable acknowledgements and the delayed-ACK browser regression.
- Verification criteria: **Met.** The delayed-ACK E2E passed in Quality gates run 47453909872; the editor remained `saving` after the earlier ACK and only showed saved after the later durable ACK.
- First detected commit: `e0195f6` (`feat(m01): connect realtime photobook editor`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0027 — Expired media blocks the entire Trash Center purge

- Stage: Stage 03
- Module: M10 Account Platform — Trash Center / M02 Media Library
- Related BRD: M10 Account Platform BRD, Trash Center; M02 Media Library BRD, media retention
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0073_trash_center.sql`, `db/migrations/0151_m02_trash_media.sql`, `db/migrations/0191_trash_media_bulk_purge.sql`, `scripts/integration_db.py`
- Evidence: Migration `0073_trash_center.sql` originally updated every expired `m10.trashed_items` row for the actor. Migration `0151_m02_trash_media.sql` adds a BEFORE UPDATE trigger that raises `media purge requires dependency review` when M02 media transitions to `purged`. Migration `0191_trash_media_bulk_purge.sql` replaces the bulk function and excludes only `M02/media` rows; it leaves the dependency-review trigger intact. The integration regression exercises expired album and media rows in one request.
- Actual behavior: The bulk cleanup skips expired M02 media so it remains pending dependency review, while independently purging eligible expired album entries. The function returns the count of rows actually purged.
- Expected behavior: Expired entries that the source module permits to purge are processed independently; media entries awaiting dependency review remain explicitly pending without preventing unrelated expired entries from being cleaned up.
- Reproduction steps: Run `MigrationIntegrationTests.test_album_trash_source_lifecycle` on a fresh disposable database. It expires an album and an M02 media entry, then invokes `app_internal.purge_expired_trashed_items`; it asserts the album reaches `purged` while the media Trash row and deleted resource remain.
- Impact: A single expired media entry can make the user-facing bulk cleanup fail repeatedly and prevent cleanup of the rest of that owner's expired trash.
- Recommended fix: Keep M02 media excluded until its dependency review defines a safe permanent purge flow; the supported cleanup now filters these rows before the guarded update.
- Verification criteria: **Met.** `MigrationIntegrationTests.test_album_trash_source_lifecycle` runs the same cleanup request with an expired album and expired media. The album is purged; the media Trash row, logical media record, and deleted resource state remain available for dependency review.
- First detected commit: `0151_m02_trash_media.sql` (migration commit in the reviewed history)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0028 — Media registration SQL call has a parameter-count mismatch

- Stage: Stage 04
- Module: M02 Media Library — legacy registration endpoint
- Related BRD: M02 Media Library, media registration and private binary binding
- Severity: LOW
- Status: VERIFIED_FIXED
- Affected files: `src/app/api/media/register/route.ts`, `src/modules/media-library/media/service.server.ts`, `src/modules/media-library/media/picker.test.ts`, `integration/media-export-artifact-live.test.ts`, `db/migrations/0086_m02_media_service.sql`, `db/migrations/0192_m02_media_registration_runtime_access.sql`, `scripts/provision_runtime.py`
- Evidence: The prior service query passed nine placeholders with eight values, while migration `0086_m02_media_service.sql` defines only `(text,uuid,text,text,text,uuid,bigint,text)`. The query now uses eight placeholders/eight values. The authenticated POST regression in `integration/media-export-artifact-live.test.ts` creates a session, calls the actual Next Route Handler with `NextRequest`, receives 200, and reads back the persisted registration through live PostgreSQL. Fresh `npm run test:db` passed 76/76 after applying migration 0192. The test exposed two additional runtime prerequisites that had been missing: an explicit `EXECUTE` grant for `register_media` and a `media_register` request-budget policy. Migration 0192 and `scripts/provision_runtime.py` now add both narrowly (`30` requests per `60` seconds).
- Actual behavior: An authenticated valid request reaches the runtime service, executes the eight-argument SQL function, and returns the registered media ID; the persisted media record is readable afterward.
- Expected behavior: The route query placeholder count and function signature agree, or the obsolete route is removed from the exposed API surface.
- Reproduction steps: Run `npm run test:m02:artifact-live -- -t "registers media through"` for the authenticated live route and `npm run test:db` for fresh migration integration.
- Impact: The valid authenticated legacy registration route now works under the least-privilege runtime role and is rate limited.
- Recommended fix: None required by current evidence; keep the narrow function grant, explicit budget policy, and live regression.
- Verification criteria: **Met.** Live HTTP + PostgreSQL regression returns 200 and verifies the persisted media row; unit coverage asserts eight SQL arguments; fresh migration suite passes.
- First detected commit: `4307b8c` (`feat(m02): add media register/list service with source ACL`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0029 — Diary snapshot can link M02 images the destination audience cannot read

- Stage: Stage 05
- Module: M01 Photobook & Diary — Diary snapshot / M02 media usage
- Related BRD: M01 §§5.19, 7.4; AC-48
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0220_m01_diary_snapshot_media_audience_acl.sql`, `scripts/integration_db.py`, `src/modules/photobooks/features/diary/diary-timeline.tsx`
- Evidence: Migration 0220 checks every active destination Page/Book reader against each selected source media before the snapshot commits. `npm run test:db` passed 91/91; `test_m01_diary_snapshot_rejects_media_unreadable_to_page_audience` proves an unshared image is rejected with no Page mutation and then succeeds after the image is shared.
- Actual behavior: A snapshot cannot add an image unreadable by any active destination reader. The transaction leaves Page version/content and usage links unchanged on rejection; explicitly sharing the source makes it available to the destination audience.
- Expected behavior: Before committing the snapshot, ensure every selected image is readable by the destination audience or require an explicit M02 share/copy choice; reject the snapshot with a recoverable message when that condition is not met.
- Reproduction steps: Give User A a private Diary image, grant User B Viewer access to a Photobook Page but no M02 grant to the image, then select the image and confirm a Diary snapshot into that Page. Read the resulting Page as User B and request the referenced M02 variant.
- Impact: A confirmed snapshot can contain selected media that is silently unavailable to other intended readers, despite the UI promising a reader-access check.
- Recommended fix: Add a transactional audience-access check for every selected source image, or route the choice through M02's explicit share/copy contract before creating the Page usage links.
- Verification criteria: **Met.** Fresh-database regression verifies rejection without side effects and success after explicit sharing; all 91 DB integration tests pass.
- First detected commit: `0c75b64` (`feat(m01): snapshot Diary entries into photobooks`)
- Last reviewed commit: `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5`

### REV-0030 — Diary timeline silently hides entries after the first 200

- Stage: Stage 05
- Module: M01 Photobook & Diary — Diary Timeline
- Related BRD: M01 §5.16 (Diary Timeline)
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0221_m01_diary_entry_cursor_pagination.sql`, `e2e/diary-ui.spec.ts`, `scripts/integration_db.py`, `src/modules/photobooks/diary.service.server.ts`, `src/modules/photobooks/features/diary/diary-timeline.tsx`
- Evidence: Migration 0221 adds stable `(event_date,id)` keyset pagination and bounded page sizes; the Diary UI appends older entries through a continuation button. `npm run test:db` passed 91/91, including 205 tied-date entries paged across multiple requests with no gaps or duplicates. Authenticated desktop/mobile Diary E2E passed 2/2 and loaded all 205 entries across the UI boundary using a fresh isolated database.
- Actual behavior: Entries after the initial page can be loaded in stable order until the timeline is exhausted.
- Expected behavior: The Timeline should expose the owner's full authorized history through pagination/continuation or clearly supported date/search filters that can reach older entries.
- Reproduction steps: Create more than 200 entries with distinct Event Dates, open the Timeline, and try to reach an entry ordered after the first 200.
- Impact: Older Diary records become effectively undiscoverable through the primary history view as the account grows.
- Recommended fix: Add a stable cursor based on `(event_date,id)` and a continuation control, or implement the specified date/search filters with a way to query entries outside the initial window.
- Verification criteria: **Met.** Fresh-database regression pages 205 entries with tied dates and verifies full ordered coverage without gaps/duplicates; authenticated desktop/mobile E2E loads beyond the initial page and reaches the oldest entry.
- First detected commit: `77ba897` (`feat(m01): add private diary entry API`)
- Last reviewed commit: `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5`

### REV-0031 — PB-08 does not preview applying a template to the current Page

- Stage: Stage 05
- Module: M01 Photobook — Template Library
- Related BRD: M01 §5.10 PB-08; §5.8 Simple Editor
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0222_m01_template_current_page_replacement.sql`, `e2e/photobook-ui.spec.ts`, `src/modules/photobooks/features/books/editor/detail.tsx`, `src/modules/photobooks/features/books/templates/template-library.tsx`, `src/modules/photobooks/service.server.ts`, `src/server/photobooks/photobook-http.server.ts`
- Evidence: The library renders the selected template as the resulting current-Page layout, shows existing content/media and overflow consequences, and requires a confirmation checkbox. Migration 0222 version-fences replacement, revokes the old Page usage links, stores page content and links for 30-day recovery, and supports a version-fenced restore command. `npm run build`, `npm run typecheck`, the focused template migration regression, and all 91 database integration tests pass. The focused authenticated desktop/mobile E2E passed 2/2 using an isolated fresh database; the default local database still has a prior checksum mismatch for `0161_m02_media_export_requests.sql`.
- Actual behavior: Users can inspect the selected layout and what happens to existing content, cancel without mutation, confirm replacement, and restore the prior Page content while its recovery window and source permissions remain valid.
- Expected behavior: Show a faithful, read-only preview of applying the selected template to the current Page, including the content/slot and overflow consequences, before exposing any confirmed replacement action. Cancel must leave the Page unchanged.
- Reproduction steps: Open the Template Library for a populated Page, choose a template, select “Xem trước thay đổi trên trang hiện tại,” inspect the resulting layout and saved-content warning, then cancel or confirm. The desktop/mobile E2E verifies cancellation, replacement, and recovery.
- Impact: The workflow now lets users evaluate the replacement and recover prior content; source media access must still be valid during the recovery window.
- Recommended fix: None required by this finding; retain the version checks, recovery path, explicit confirmation, and desktop/mobile regressions.
- Verification criteria: **Met.** Fresh-database command/recovery coverage and authenticated desktop/mobile E2E prove preview, cancel without mutation, confirmed replacement, and recovery. E2E uses a fresh isolated database because the default local DB's recorded checksum for migration 0161 does not match the checked-in source.
- First detected commit: `b8e05de` (`feat(m01): preview templates on current page`)
- Last reviewed commit: `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5`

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

## Partial Review Checkpoint — 2026-12-04

- Review start state: branch `master`; REVIEW_HEAD `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`; clean working tree; prior fully reviewed commit remains `d17dd73d933f0cd5d4578ef77462c2096aca5aee`. There are 58 commits in `REVIEW_BASE..REVIEW_HEAD`, including broad module/API refactoring, M01 feature work, M02 cleanup changes, documentation, generated Knowns state, and follow-up fixes. Do not advance the fully reviewed base until every commit and the full cumulative diff have been checked.
- Reviewed the latest realtime checkpoint commits `acf13f6` (preserve session hash in authorization), `b813690` (PostgreSQL numeric version assertion), `10269a1` (socket-loss reconnect E2E), plus the current realtime migrations/service and relevant cumulative diff. The session hash is now retained from the authenticated Hocuspocus context; the browser test closes the established Owner socket, asserts offline then saved/reconnected states, and continues with synchronization and revocation assertions. No concrete defect was established in this focused slice.
- Reconciled the Build Report through the latest checkpoint. It records successful CI run `47290330129` for the prior realtime source commit and says run `47292729554`, which includes the new reconnect regression, is pending. Therefore the new reconnect behavior is not yet verified by a completed CI run. REV-0018 through REV-0020 remain open as recorded; no status changes are justified by the inspected evidence.
- This is a partial review only: individual review and cumulative-diff review remain outstanding for the other commits and modules in the 58-commit range, along with the complete implementation assessment and updated coverage. No tests were run; no database, Docker volume, source, migration, or Build Report was changed. Counts remain Open Critical 0, High 1 (REV-0018), Medium 5 (REV-0015, REV-0016, REV-0017, REV-0019, REV-0020), Low 0; Fixed Pending Review 8; Verified Fixed 6. Continue from the same REVIEW_BASE and REVIEW_HEAD, including all intervening commits.

## Reconnect CI and Published Reader Reconciliation — 2026-12-04

- Rechecked live repository state: HEAD remains `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`, branch `master`, with only this reviewer-owned file modified. The 58-commit review range is unchanged.
- Queried GitHub Actions for source commit `10269a10bf24b850861247fcf34298a7f531838f`. Run `47292729554` is now `completed` with conclusion `cancelled`, not pending and not successful; the run-jobs endpoint returned no jobs. Therefore the newly added reconnect browser regression has no completed CI evidence. The workflow configuration does include the Photobook desktop/mobile E2E step, but a canceled run does not satisfy REV-0020's successful-run criterion.
- Inspected migration 0177 and the later read projection in migration 0181 against REV-0018's required role-aware immutable publication and per-Page privacy behavior. The implementation adds an immutable publication snapshot and checks current resource access when projecting snapshot Pages. This is implementation evidence, but the required reviewer reproduction and all criteria (including revoke/no-private-metadata behavior) have not yet been completed in this review; leave REV-0018 OPEN pending full verification.
- This additional review did not identify a new finding with sufficient reproduction evidence. No status or count changes. Continue individual commit review and full cumulative-diff review from the recorded base; the full review remains incomplete.

## M01 Page Operations and M02 Orphan Cleanup Review — 2026-12-04

- Reviewed the final SQL implementations and associated cumulative changes for migrations 0180 (Page access override), 0182 (add/duplicate Page), 0184 (recoverable delete/restore), and 0185 (reorder), plus migration 0183 and its M02 worker/cleanup integration. The page commands use command receipts, version checks, owner/editor authorization, and audit/outbox writes; the final 0185 Page Manager projection restores the editor-aware `can_manage_pages` value that migration 0184's intermediate replacement temporarily returned as owner-only. Reorder preserves fixed positions for inaccessible private Pages, and the M02 cleanup receipt checks that no artifact or part checkpoint references the object before recording cleanup completion.
- These are static findings from current source and migrations; no local database/Storage race was reproduced. I found no confirmed residual defect in this slice and made no finding/status changes.
- Coverage is still partial: most individual commits and full cumulative diff remain unchecked. REVIEW_BASE and REVIEW_HEAD are unchanged; no tests, database operations, Docker volume changes, source edits, or Build Report edits were made. Continue with the remaining commits and reconcile findings only when their verification criteria are met.

## REV-0019 and REV-0020 Evidence Reconciliation — 2026-12-04

- Current source and E2E now meet the implementation portions of REV-0019: whitespace title shows an accessible alert, marks the input invalid, sends no POST, and clears when a valid title is entered. GitHub run `47290330129` succeeded, including its Photobook E2E step. Moved REV-0019 from `OPEN` to `FIXED_PENDING_REVIEW`; the reviewer has not independently rerun the browser regression.
- The same successful run plus the workflow's explicit media Playwright command and desktop/mobile projects show that the previously absent E2E gate is now active. Moved REV-0020 from `OPEN` to `FIXED_PENDING_REVIEW`. Its deliberate-failure propagation criterion has not been exercised, so do not mark it verified.
- Counts: Open Critical 0; Open High 1 (REV-0018); Open Medium 3 (REV-0015, REV-0016, REV-0017); Open Low 0; Fixed Pending Review 10; Verified Fixed 6. The canceled reconnect run `47292729554` does not alter these statuses. Full range review remains incomplete.

## Published Page Snapshot Lifecycle Review — 2026-12-04

- Compared the approved immutable Publication rules (BR-PB-013 and AC-12) with migrations 0184/0185. Found a reproducible source-level inconsistency: Page soft deletion correctly creates a Revision Draft, but the Published Reader filters the immutable snapshot through a live Page resource predicate that rejects soft-deleted Pages; restoring the Page makes it reappear in the same publication. Added REV-0021 (MEDIUM, OPEN). This is static evidence; the proposed isolated database reproduction has not been run.
- Counts: Open Critical 0; Open High 1 (REV-0018); Open Medium 4 (REV-0015, REV-0016, REV-0017, REV-0021); Open Low 0; Fixed Pending Review 10; Verified Fixed 6. The full 58-commit review remains incomplete.

## Repeated Page Recovery Review — 2026-12-04

- Inspected the recovery table and delete/restore transaction paths in migration 0184 and the current database regression. The recovery table permits one row per Page, restore retains the row with `restored_at` populated, and the delete path always inserts a new row. A second deletion after a successful restore therefore conflicts with the primary key. The existing regression covers only one cycle. Added REV-0022 (MEDIUM, OPEN); no database reproduction was run.
- Counts: Open Critical 0; Open High 1 (REV-0018); Open Medium 5 (REV-0015, REV-0016, REV-0017, REV-0021, REV-0022); Open Low 0; Fixed Pending Review 10; Verified Fixed 6. The full 58-commit review remains incomplete.

## REV-0016 Text Policy Reconciliation — 2026-12-04

- Rechecked the current Photobook Create UI, service, base migration, E2E, and successful CI run `47290330129`. Both inputs lack `maxLength`; the E2E checks unlimited DOM values and persists a title longer than 120 characters plus a description longer than 2,000 characters. The successful run includes the Photobook E2E step. Moved REV-0016 from `OPEN` to `FIXED_PENDING_REVIEW` because the previous UI/API policy mismatch is addressed, pending independent reviewer reproduction.
- Counts: Open Critical 0; Open High 1 (REV-0018); Open Medium 4 (REV-0015, REV-0017, REV-0021, REV-0022); Open Low 0; Fixed Pending Review 11; Verified Fixed 6. Full range review remains incomplete.

## M01 Disconnect Publish Authorization Review — 2026-12-04

- Reviewed the publish-grant function against the M10 Disconnect state transition and approved D34. Membership rows remain present after the Space freezes, but `publish_photobook` checks only membership existence, grant state, and account state; it does not require an active Space. Thus a previously authorized Editor can create a new Publication after Disconnect. Added REV-0023 (HIGH, OPEN) from static SQL/spec evidence; no database reproduction was run.
- Counts: Open Critical 0; Open High 2 (REV-0018, REV-0023); Open Medium 4 (REV-0015, REV-0017, REV-0021, REV-0022); Open Low 0; Fixed Pending Review 11; Verified Fixed 6. The full 58-commit review remains incomplete.

## M01 Simple Editor and Page Override Review — 2026-12-04

- Reviewed commits `4c29bd8` (Simple Page text editing) and `2bbdd8d` (Page privacy override) at the SQL, service/HTTP, and current integration-test level. The edit command uses a version-fenced Page row, rejects editing a non-text target, gates Book Editor grants on an active Couple Space, gates private Pages on a Page Editor grant, and advances the Book to a Revision Draft after publication. The override command is owner-only, confirmation-required, version-fenced, and records receipt/audit/outbox entries. No additional defect was established in this slice.
- This was static review; no database/browser tests were run. REVIEW_BASE and REVIEW_HEAD remain `d17dd73d933f0cd5d4578ef77462c2096aca5aee` and `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`, respectively. The other commits and full cumulative diff remain outstanding.

## M01 Page Count and Reorder Limit Review — 2026-12-04

- Compared the service and SQL reorder input bounds with the approved M01 page-count policy and the unrestricted Page-add command. The client/service/database reject a reorder list above 1,000 while creation has no corresponding ceiling or notice. Added REV-0024 (MEDIUM, OPEN) from static source/spec evidence; no 1,001-Page database reproduction was run.
- Counts: Open Critical 0; Open High 2 (REV-0018, REV-0023); Open Medium 5 (REV-0015, REV-0017, REV-0021, REV-0022, REV-0024); Open Low 0; Fixed Pending Review 11; Verified Fixed 6. The full 58-commit review remains incomplete.

## API and Module Refactor Review — 2026-12-04

- Reviewed the auth route split and sampled backup, export, and notification wrappers in `dbaf690`, plus the auth runtime and representative media/Photobook HTTP import updates. The static route files pass fixed action names to the existing shared handlers; callers and E2E specs still use the same public URLs. The local Next.js Route Handler guide confirms the route file convention and that a route file claims all HTTP methods at that path. The repository code rules call for thin route wrappers and `@/` imports across module boundaries; the sampled changes follow those conventions.
- `git diff --check dbaf690^ dbaf690 -- src` reported no whitespace errors. This is a static, sampled review only: the large refactor's complete cumulative diff, all moved module files, and runtime behavior remain outstanding. No additional finding was established in this slice.
- Overall counts remain Open Critical 0; Open High 2 (REV-0018, REV-0023); Open Medium 5 (REV-0015, REV-0017, REV-0021, REV-0022, REV-0024); Open Low 0; Fixed Pending Review 11; Verified Fixed 6. The full 58-commit review remains incomplete.

## Realtime Revocation Delivery Review — 2026-12-04

- Compared the M01 realtime authorization hooks and persistent access function with the approved M01 requirement for permission revocation. Access is rechecked for incoming WebSocket messages, and the current browser regression verifies that a revoked Editor cannot persist a later edit. The Hocuspocus document update path broadcasts each accepted update to all currently connected document clients without an authorization filter; no grant/session-change path closes an already-connected revoked client. Added REV-0025 (HIGH, OPEN) for continued live Page delivery after revocation. Static evidence only; the two-session revocation/read-delivery reproduction was not run. Also checked CI run `47292729554` for reconnect coverage; GitHub reports it completed with `cancelled`, so it does not verify that regression.
- Counts: Open Critical 0; Open High 3 (REV-0018, REV-0023, REV-0025); Open Medium 5 (REV-0015, REV-0017, REV-0021, REV-0022, REV-0024); Open Low 0; Fixed Pending Review 11; Verified Fixed 6. The full 58-commit review remains incomplete.

## Published Reader Implementation Reconciliation — 2026-12-04

- Rechecked REV-0018 against migration 0177, the current Photobook service, the PostgreSQL integration assertion, the Viewer browser regression, and successful CI run `47290330129`. The current code provides the previously missing Published snapshot path, hides subsequent Draft edits from Viewers, and denies a revoked Viewer. Moved REV-0018 from `OPEN` to `FIXED_PENDING_REVIEW`; no local database or browser test was run, so independent verification remains open.
- Counts: Open Critical 0; Open High 2 (REV-0023, REV-0025); Open Medium 5 (REV-0015, REV-0017, REV-0021, REV-0022, REV-0024); Open Low 0; Fixed Pending Review 12; Verified Fixed 6. The full 58-commit review remains incomplete.

## Realtime Save-State Review — 2026-12-04

- Compared the collaboration UI's status transitions with M01 BRD AC-37 and the durable update acknowledgment from the WebSocket POC. The UI sets `saving` on local document changes but sets `saved` for every durable acknowledgment without tracking newer pending updates. Added REV-0026 (MEDIUM, OPEN) from static code/spec evidence; no delayed-ack browser reproduction was run.
- Counts: Open Critical 0; Open High 2 (REV-0023, REV-0025); Open Medium 6 (REV-0015, REV-0017, REV-0021, REV-0022, REV-0024, REV-0026); Open Low 0; Fixed Pending Review 12; Verified Fixed 6. The full 58-commit review remains incomplete.

## M01 Publish Grant Commit Review — 2026-12-04

- Inspected the migration, authenticated route, service/HTTP boundary, and database/service/HTTP regressions from `324c5af`. The Owner-only grant command validates the active Editor/account and records command, audit, and outbox state; the publish command checks the separate grant and account, but neither command requires the retained Couple Space/membership state to be active. This confirms REV-0023's disconnect/frozen-space authorization gap. No local database test was run; no second finding was established in this commit slice.
- The successful CI run `47290330129` later in the range contains the database and Photobook privacy jobs, but its coverage does not include the disconnect/freeze-then-publish scenario. The issue therefore remains OPEN.

## Formatting and Checkpoint Commit Audit — 2026-12-04

- Completed individual review of `6f11c18`: parsed syntax trees for all six changed TypeScript files are equivalent to their parent after normalizing grouping parentheses; inspected token changes are limited to line layout, type-member separators, and trailing commas. `git diff --check` passes. No behavior change was established.
- Completed individual review of `14ddabe` and `59b71d9`: the Build Report/task checkpoints accurately describe the preceding create-form remediation and Published Reader implementation, preserve reviewer ownership, and distinguish task completion from M01/overall Goal completion. Their historical CI statuses are explicitly recorded as in-progress/pending at checkpoint time; later current-run evidence is reconciled elsewhere in this file. No source or migration changes were included in these commits.
- These reviews did not verify the remaining commit range or its cumulative diff. Counts and review base/head remain unchanged.

## Published Reader Commit Audit — 2026-12-04

- Completed individual review of `67a4567` across its migration, route, service/HTTP boundary, browser UI, PostgreSQL and browser regressions, runtime grants, and task/report checkpoint. The snapshot table is immutable to application writes, publishing is owner-confirmed/version-fenced/idempotent at this commit, and Viewer/Commenter projections use the stored snapshot with current Page ACL filtering. The later current projection also allows an existing Published snapshot to remain visible while the Book has a Revision Draft. No additional finding was established beyond REV-0021's already-open soft-deleted-Page snapshot behavior and the known incomplete full Reader/navigation scope. No local DB/browser test was run.
- Counts, REVIEW_BASE, and REVIEW_HEAD remain unchanged; the cumulative diff and remaining 52 commits are still outstanding.

## M01 Text-Policy and Verification Commit Audit — 2026-12-04

- Completed individual review of `b57538b`: removed the unapproved 120-character title and 10,000-character text caps from the Page editor UI, service, and migration while retaining non-whitespace title validation and the total bounded JSON request reader. This aligns with the approved field policy and REV-0016. `ef700e3` adds DOM assertions that the Create title/description have no maxLength restriction; `655c2c4` fixes the PostgreSQL fixture parameter by explicitly casting it to text before `jsonb_build_object`.
- Reviewed `66a3b6c`, `7d4f75b`, and `53e0be8` as policy, task-state, and CI checkpoints. Their claims align across the Build Report and Knowns task notes. GitHub Quality gates run `47072652438` is confirmed completed successfully on `655c2c4`; the report records its Photobook desktop/mobile E2E and other gates as passing. No additional functional finding was established. `git show --check` reports a trailing blank line at EOF in the task file changed by `7d4f75b`; this is a documentation formatting issue, not a behavior finding.
- No tests were run locally. The source edits currently present in the working tree are not part of this committed slice. The full cumulative diff remains outstanding; REVIEW_BASE and REVIEW_HEAD remain unchanged.

## M01 Page Access and Manager Commit Audit — 2026-12-04

- Completed individual review of `2bbdd8d` and its checkpoint `36a7d7f`: the Page override is Owner-only, confirmed, version-fenced, idempotent for exact retries, audited, and emitted to the outbox; tests cover Editor/Viewer denial, conflicting replay, stale versions, Page filtering for published readers, and inherited-access restoration. Existing ACL projections recheck current Page access. Reviewed `c5585e2` and checkpoint `88c8c29`: manager state exposes Page access modes only to the Book Owner, and the UI presents owner-only responsive controls with explicit confirmation, refresh-after-success, and stale/forbidden/network feedback. E2E covers owner mode changes and absence of controls for Editor and Viewer.
- GitHub Quality gates runs `47077567131` (`2bbdd8d`) and `47078063104` (`6f11c18`) are cancelled, so neither independently verifies the source/checkpoint. The later run `47082127904` for `c5585e2` completed successfully and covers the responsive Page Manager changes. No additional functional finding was established in this slice. `git show --check` reports a trailing blank line at EOF in the Knowns task file changed by `36a7d7f`.
- No tests were run locally. The full cumulative diff remains outstanding; REVIEW_BASE and REVIEW_HEAD remain unchanged. Current uncommitted working-tree edits are outside the committed review target and were not inspected as part of these commit conclusions.

## M01 Page Creation and M02 Cleanup Commit Audit — 2026-12-04

- Completed individual review of `9375578` and checkpoint commits `49cda49` and `3b84424`. The additive Page command serializes order allocation on the Book row, supports idempotent add/duplicate, checks active Book Editor access and current source-Page readability/version, refreshes duplicated element IDs, preserves Page privacy overrides, copies no grants, and records audit/outbox state. Service/HTTP/UI and PostgreSQL/browser regressions cover concurrent independent adds, retry, stale source versions, Page identity, and privacy behavior. Successful Quality gates run `47122082368` for `9375578` is confirmed; the follow-up accurately records the clean-runner DB/E2E gates and task state.
- Completed individual review of `dd4c86d`: migration 0183 and the worker path mark rejected library exports failed under the last lease token, queue the uploaded object only when no checkpoint/artifact references it, and retry ambiguous checkpoint responses before queueing. Worker, cleanup-script, and PostgreSQL regression paths cover authorization rejection, committed checkpoint ambiguity, bounded deletion, and retry after Storage failure. Run `47124742158` for this commit is cancelled; Build Report records local randomized DB integration and other checks passing, but independent reproduction remains pending. The cleanup runner has no production schedule configured.
- No tests were run locally. REV-0017 is `FIXED_PENDING_REVIEW`, not verified fixed. Current uncommitted working-tree edits are outside the committed review target. The full cumulative diff remains outstanding; REVIEW_BASE and REVIEW_HEAD remain unchanged.

## Review Finding Fixes — 2026-12-04

- REV-0017 is now `FIXED_PENDING_REVIEW`: migration 0183 and the export worker durably track orphan cleanup candidates, fence deletion to exact unreferenced keys, and preserve ambiguous objects. Knowns task OS-90CAT6 records the worker and fresh PostgreSQL/Storage regressions as passing; CI is still pending.
- REV-0021 is now `FIXED_PENDING_REVIEW`: migration 0189 adds a Published Page access predicate that checks current book/Page permissions without treating Draft soft deletion as publication removal, then routes the immutable snapshot projection through it.
- REV-0022 is now `FIXED_PENDING_REVIEW`: migration 0189 gives recovery rows distinct IDs, enforces one active recovery per Page, and marks only the active recovery restored so repeated delete/restore cycles can be recorded.
- REV-0023 is now `FIXED_PENDING_REVIEW`: migration 0189 rejects publish-grant changes and Editor publications unless the retained membership, Couple Space, and account are active; Owner publications remain supported.
- REV-0024 is now `FIXED_PENDING_REVIEW`: removed the 1,000-Page service/database limit while retaining payload shape, uniqueness, authorization, and stale-version checks.
- REV-0025 is now `FIXED_PENDING_REVIEW`: the collaboration server reauthorizes every connected recipient before handling an update and removes unauthorized sockets before Hocuspocus broadcasts that update.
- REV-0026 is now `FIXED_PENDING_REVIEW`: the editor tracks local Yjs update hashes and only reports Saved after all local hashes have matching durable acknowledgements; reconnect sync alone no longer clears pending work.
- REV-0015 remains `OPEN`: a portable bounded cleanup runner, scheduler command, and runtime RPC grants are prepared, but this workspace has no production target or runtime credentials to configure and verify. Runtime-role database/Storage behavior, a recurring schedule, monitoring, and retry evidence are still required.
- Current counts: Open Critical 0; Open High 0; Open Medium 1 (REV-0015); Open Low 0; Fixed Pending Review 19; Verified Fixed 6. Knowns TypeScript diagnostics are clear for the edited service and editor files. No tests or database migration were run locally; the seven findings moved from OPEN require independent database/browser/runtime reproduction before verification.
- REVIEW_BASE and REVIEW_HEAD remain unchanged. This implementation reconciliation does not complete the full 58-commit review or M01 P0.

## M01 Page Recovery Commit Audit — 2026-12-04

- Completed individual review of `67cc615`, recovery checkpoint `04bde69`, and task-state sync `36bf3d9`. The recovery command preserves the Page record/source media, confirms and fences delete/restore by Book/Page versions, authorizes Owners and active Editors with current Page access, prevents deleting the final active Page, and returns the same Page ID/content/privacy on restore. The responsive UI and service/API regressions cover confirmation, role access, stale versions, idempotent retries, and delete/restore persistence. The current static projection exposes the soft-delete snapshot inconsistency and recovery table permits one row per Page, matching REV-0021 and REV-0022; no additional finding was established. GitHub Quality gates run `47132308267` for `67cc615` completed successfully.
- The checkpoint's local DB/E2E/test claims and `in-review` task state are consistent with its changed scope; `36bf3d9` adds the separate in-progress source-refactor task without modifying product code. No local tests were run by this reviewer. The full cumulative diff remains outstanding and REVIEW_BASE/REVIEW_HEAD are unchanged.

## API and Module Refactor Commit Audit — 2026-12-04

- Completed individual review of `dbaf690` and checkpoint `2f49944`. Module renames preserve file content apart from import rewrites; the auth runtime, HTTP services, test imports, and Next route wrappers point to the renamed modules. Static route checks found 62 action wrappers whose fixed action strings match their URL folder names; private `_handlers` preserve the prior GET/POST behavior and resource parameter routes retain the existing URL structure. The new code rules and Goal/Build Report updates describe the resulting folder map and alias conventions.
- Quality gates run `47248777914` for `dbaf690` passed lint and typecheck but failed `npm test`: Vitest could not resolve the newly used `@/` aliases in the renamed modules. Later commit `29f3f3f` adds the `./src` alias to all nine Vitest config files; the subsequent successful full Quality gates run `47290330129` includes this fix. No application behavior defect remained after that follow-up. `git show --check` found a trailing blank line at EOF in `.knowns/tasks/OS-XHCP6N.md`.
- No local tests were run. The full cumulative diff remains outstanding; REVIEW_BASE and REVIEW_HEAD remain unchanged.

## M01 Page Reorder Commit Audit — 2026-12-04

- Completed individual review of `d8da504` and checkpoints `82077c3`, `7060c0f`, and `c760fa7`. The reorder API and SQL require an exact complete set of currently manageable Pages with current Page versions and Book version, preserve hidden private Pages in their existing slots for Editors, maintain dense active order, and record an idempotent command receipt, audit event, and outbox event. The UI exposes keyboard-operable Move Up/Down controls for manageable Pages. The 1,000-entry service and SQL input caps remain in committed `REVIEW_HEAD` and are tracked by REV-0024; the worktree contains separate uncommitted changes to address them. No additional finding was established.
- The source commit has no direct push-triggered run returned by the GitHub commit-run lookup. Build Report records fresh PostgreSQL, desktop/mobile E2E, unit, lint, typecheck, requirements, and build checks passing locally; later full successful run `47290330129` on descendant `b813690` includes these committed changes. Checkpoints preserve Page Manager task scope and mark the parent task in-review rather than complete for all of M01.
- No tests were run locally. Current uncommitted user edits remain outside the committed review target. The full cumulative diff remains outstanding; REVIEW_BASE and REVIEW_HEAD remain unchanged.

## M01 Realtime Collaboration Commit Audit — 2026-12-04

- Completed individual review of `68f07e0`, `0ea79a8`, `bf9b323`, `13c9420`, `d671b21`, `96b3afa`, `918bf62`, `37af4be`, `bfabf37`, `5b12fba`, `247b9bd`, `a0cf738`, `53cc505`, `e0195f6`, `a01c00b`, `acf13f6`, `b813690`, `eb5010f`, `9ec47de`, `07638c3`, `10269a1`, `eed95b2`, and `6beebc8`. The sequence adds durable Yjs update storage and role checks; ten-minute session-bound collaboration tickets and an authenticated HTTP issuance endpoint; Draft Page baselining and transactional materialization into canonical Page title/body while preserving other JSON elements; then the browser provider, presence, reconnect coverage, and task/CI checkpoints.
- The committed server rechecks a sender's authorization before saving each inbound update, and transactionally persists the update plus canonical Page state before acknowledging. The existing REV-0025 remains supported: the committed server does not reauthorize already-connected recipients before broadcasting updates, and its revoke regression checks only that the revoked Editor's next write does not persist. REV-0026 also remains supported: the initial editor marks Saved on any durable-update acknowledgment without tracking outstanding local update hashes. Both issues are already recorded; no additional finding was established in this slice.
- Commit `acf13f6` corrects the earlier `a0cf738` session-hash destructuring error in document load and message handling. Commit `b813690` corrects a PostgreSQL bigint string assertion in E2E. The CI sequence recorded in the Build Report shows run `47290330129` succeeded on `b813690`, including PostgreSQL/WebSocket integration and responsive Photobook E2E. This supports the recorded checks but does not clear the revocation-delivery or save-acknowledgment findings.
- No tests were run locally. The current uncommitted server/editor/migration changes remain outside the committed target. The full cumulative diff remains outstanding; REVIEW_BASE and REVIEW_HEAD remain unchanged.

## Remaining M01 Commit Audit — 2026-12-04

- Completed individual review of `9f96479`, `324c5af`, `e40f315`, `e886f82`, `4c29bd8`, and `7ccca78`. `9f96479` changes only this reviewer-owned Findings document and reconciles the then-current M02/M01 findings. `324c5af` adds the separate Editor publish flag, owner-only grant/revoke command, and Publish authorization; the missing active Couple Space check is already tracked by REV-0023 and was later fixed only in the uncommitted migration 0189. `4c29bd8` adds the version-fenced Page text command, authenticated edit route, and Simple Editor; its then-present 120-character title and 10,000-character body limits were explicitly removed in `b57538b`, and whitespace-only Book-title feedback was later added in the create UI. `e40f315`, `e886f82`, and `7ccca78` are Build Report/Knows checkpoint updates, not application changes; their described implementation and local verification scope match the preceding source commits, with CI confirmation still recorded separately.
- No additional finding was established in these commits. No local tests were run; review evidence is static source, diff, and committed CI/report records.

## Cumulative Diff Reconciliation — 2026-12-04

- Reconciled the complete `d17dd73` to `6beebc8` cumulative diff against the 58 individually reviewed commits. The API/module move preserves the existing route methods and action names; the Vitest alias regression introduced during the move is corrected by `29f3f3f`. Page privacy, duplication, recovery, and reorder commands continue to use current access/version checks and preserve hidden Page slots where required. Cross-commit interactions between immutable Published snapshots and live Page lifecycle remain tracked by REV-0021 and REV-0022; Editor publishing after Couple Space freeze remains REV-0023; the committed 1,000-Page reorder cap remains REV-0024.
- The realtime chain persists and materializes authorized Draft title/body edits before durable acknowledgment, and ticket resolution is session- and Page-scoped. The committed broadcast path and UI save status still have the separately tracked revocation and acknowledgment gaps REV-0025 and REV-0026. The M02 export worker/cleanup changes retain their independent findings, including the unscheduled production cleanup runner REV-0015. These existing findings cover the material issues found in the cumulative review; no additional finding was established.
- Confirmed the exact base and head SHAs and that `git rev-list` reports 58 commits; the coverage ledger contains all 58 hashes with no missing or extra entries. `git diff --check` reports trailing blank lines in several Knowns-generated task notes and migration `0182`; no source/runtime defect was identified from those formatting warnings.
- The committed `REVIEW_HEAD` excludes the user's uncommitted changes. I preserved the current edits across Knowns records, source, migrations, scripts, and this Findings document, and did not use them as evidence for the committed range. No tests or database operations were run.

## Expanded Repository History Review — Complete — 2026-12-04

- Scope expanded at the user's request from the prior 58-commit slice to the complete `master` history: root `ae050dfd8e8cafb0cbb4670269fef58999cb8dbe` through `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4`, 498 commits total. All 439 commits from `ae050df` through and including `d17dd73` and the remaining 58 commits through HEAD were individually audited; root-to-HEAD cumulative reconciliation and commit-hash coverage are also complete.
- The checkout also has one stash ref with two stash-generated commits. They contain a Build Report checkpoint line and an empty index snapshot, with no source or migration changes; they are outside the 498-commit `master` history.
- The individual-diff audit is complete through all 497 non-root commits. Do not mark the expanded review complete until the full root-to-HEAD cumulative state has been reconciled and coverage is checked against Git history.
- Progress checkpoint: statically reviewed the foundation/authentication/MFA flows, selected pairing and disconnect transitions, base object ACL/grant/download functions, and current account/media service boundaries. No additional confirmed finding emerged from this checkpoint; it is not an individual review of all 439 earlier commits, and no tests or database operations were run.
- Follow-up static pass: checked profile-field grants and projections, Couple Profile revisions, notification source filtering, account export artifacts, upload reservation/reuse/cancel/finalize transitions, gallery search/pagination bounds, and the private media byte-delivery handlers. The 0055 migration files share a numeric prefix, but the runner keys applied history by the full filename, so they are distinct and ordered safely. No additional confirmed finding emerged in that checkpoint; the individual audit is now complete as recorded in the batch entries below.
- Expanded-history finding: migration 0151's intentional M02 media purge guard conflicts with migration 0073's all-expired bulk update. A single expired media row raises from the trigger and aborts cleanup for every row in that request. Recorded as REV-0027; no database reproduction was run.
- M02 follow-up checkpoint: inspected the initial media/album registration and ACL paths, explicit media sharing and binary resolution, upload reservation/finalization/cancellation, duplicate-reuse/separation decisions, and the service boundary. These reviewed excerpts retain session checks, ownership/read-access validation, immutable upload intent, and exact content-integrity matching; no additional issue is confirmed from this slice. This is a feature-path checkpoint, not an individual audit of every pre-`d17dd73` commit.
- Album/gallery checkpoint: reviewed the album write lock, membership/sharing decisions, metadata and cover commands, source-aware trash transitions, album cursor listing, album-media pagination/order, captured metadata, original filenames, and timeline cursor predicates. The source paths preserve active write context, current resource ACLs, version fencing, hidden-member position slots, and paired cursor values; no further confirmed defect from this checkpoint. Bulk Trash expiry remains tracked separately as REV-0027.
- Media metadata/filter checkpoint: inspected the paginated media/detail projections, metadata and memory-date writes, favorite versioning, tag updates/copying, uploader choices, and the layered search predicates for media type, uploader, memory/upload dates, timezone, and album membership. These paths retain ACL filtering, pair cursor components, and bounds; no additional confirmed issue from this slice. No tests or database operations were run.
- Media binary checkpoint: inspected the variant recipe and begin/finalize/read functions, original-download ACL changes, storage dashboard aggregation, and bounded multi-item picker projection. Access remains tied to current resource permission (and explicit `can_download` for shared originals); pending variants are not returned as ready. No additional confirmed issue from this slice; no runtime checks were run.
- Image-editor retry cross-check: the UI preserves its pending command across an uncertain save, and `PrivateStorage.write` verifies exact existing-object length/hash before treating a retry as successful. This resolves the apparent repeated-write concern for identical variant bytes; no finding was added.
- Upload/gallery UI checkpoint: inspected batch album/tag operations, selection retention for failed items, upload retry/status flow, duplicate choice, pending-upload recovery by exact size/hash, and cancellation behavior. The UI keeps retryable item state and the server rechecks resolution; no additional confirmed issue from these excerpts.
- Early-history commit audit: reviewed the first 25 commits after the root individually: `69e95c4`, `4b1ac04`, `77502eb`, `7a5acc8`, `f005fd0`, `5e29ee7`, `e083033`, `cf831c9`, `e34fd0f`, `2392850`, `c6c3dd3`, `de5af39`, `8290e13`, `d048d5e`, `1a9c571`, `d2aecc1`, `d51e4f9`, `14b7c7c`, `b85bd2e`, `30753a9`, `04f05d1`, `6360a63`, `072dd0e`, `2a59ea8`, and `545dda1`. This batch establishes the repository audit/source inventory, scaffold and CI gates, transaction/migration setup, canonical ownership/deny-by-default access, and verified provider-backed session issuance. Current scanner and source-inventory code preserve the documented heuristic/traceability limits; the session path calls provider identity verification before issuing the app session and enforces active account/session checks. No new defect was confirmed in this batch. This covers those commit diffs, not the later revisions to the same systems.
- MFA commit audit: reviewed the next 25 commits: `182e9d7`, `9c91653`, `3ccc588`, `fad2d06`, `f84134b`, `525017f`, `ae828a4`, `3ff2d16`, `773cdb5`, `f66b687`, `1391369`, `c5557eb`, `f588fa6`, `016c26a`, `79e7a4a`, `a048f47`, `235b7fd`, `93d060f`, `60673e5`, `d87aa8a`, `2452b43`, `5cee3b3`, `5f157d9`, `c87ddc7`, and `3f3923e`. The source/migration chain binds provider factors to application enrollment rows, gates session issuance on verified MFA assurance, atomically invalidates app sessions on MFA changes, and preserves removal/recovery receipts for uncertain provider/database outcomes. The formatting checkpoint has non-whitespace adjustments but remains aligned with the following API/UI state; no additional confirmed defect from this batch. No tests or database operations were run.
- Recovery and pairing commit audit: reviewed the next 25 commits: `26f0e28`, `4700c60`, `37f8fe3`, `8123fb4`, `f5bfacb`, `031e75d`, `18c370d`, `c7ace5f`, `3fda344`, `08e78f1`, `6e46fc6`, `68cd782`, `a05df04`, `4c6c6ba`, `7b8d3d3`, `f0157c2`, `a676395`, `70f8508`, `b4288aa`, `843e3e2`, `599acaf`, `2a8de59`, `e8d90cb`, `7a19759`, and `b3dced7`. The credential-reset proof is consumed before Auth redemption, encrypted proof state is origin-bound, credential changes fence/revoke old sessions, and pairing keeps invitation capability hashes private while requiring both identities' consent under ordered account locks. Current endpoints/services preserve the explicit proof and identity checks. No new confirmed defect in these commit diffs; no tests or database operations were run.
- Pairing/disconnect/ACL commit audit: reviewed the following 25 commits: `02959b2`, `de53a62`, `098d79b`, `378c905`, `b83b102`, `8d70716`, `d8a8ae1`, `108eda0`, `f863824`, `d30f600`, `600f639`, `a54c91e`, `bca5674`, `e6f9541`, `49bcadf`, `88eab7a`, `2b4a028`, `9e28f40`, `c09200c`, `ede03dc`, `44f07b8`, `f362b09`, `26f0511`, `a4ae276`, and `29d8c98`. Request budgets commit separately, disconnect requires fresh signed proof and serializes with shared writes, access projections require current grants/Space lifecycle, and owner revoke remains available. Role grants are gated by explicit module/kind policy; no new confirmed defect in this batch. No tests or database operations were run.
- Permission/storage/profile commit audit: reviewed the next 25 commits: `4ee303a`, `f95cba0`, `7814f49`, `39c745a`, `6c65425`, `4eaa521`, `6bdecb7`, `dadb1da`, `17ac66d`, `031258f`, `bc42a67`, `219c729`, `ab9a403`, `a3687d4`, `ed9e280`, `0b5a979`, `094c54d`, `63bf085`, `acc8699`, `c9c3025`, `d1e1adf`, `8bf4dbc`, `7c43ff0`, `f2ea255`, and `46ca7b8`. Download resolution binds bytes to immutable storage metadata, checks domain authorization before and after Storage I/O, and returns no storage URL; permission routes keep owner-grant and active-Space checks. Profile/avatar access is private or rechecked against M02 resource access. The Stage 02 report describes evidence and limitations; no additional confirmed source defect in this batch.
- Profile, Couple Profile and preferences commit audit: reviewed the next 25 commits: `2a6f56b`, `6fbcb39`, `8a5ef95`, `bafe38a`, `8d76fe1`, `61559b2`, `d76442c`, `b2645fc`, `150ef02`, `d28576e`, `0f50497`, `fd1a532`, `0f3602b`, `1781924`, `c6fee46`, `a74a96f`, `51f9670`, `4cd6341`, `edda8d9`, `25bf8aa`, `22bc228`, `7827751`, `8cb17c6`, `68008ae`, and `db499b7`. Optional personal fields require explicit per-field grants and the read projection rechecks the media ACL for avatar references. Couple Profile edits use active-Space gates, optimistic versions and immutable revision rows; personal preferences remain account-scoped. No new confirmed defect in this batch. No tests or database operations were run.
- Notification, trash, export and backup commit audit: reviewed the next 25 commits: `37a0031`, `66e35a6`, `84d3048`, `06b9189`, `9ea68c8`, `1689b7f`, `e0d8f42`, `8d4ac2d`, `ca80eb3`, `19fd408`, `c065d4d`, `320ba3e`, `1b47486`, `abd9232`, `e3aaf29`, `92221bd`, `49d5d25`, `e303d7a`, `33b1e32`, `9de68ab`, `d8ea1fb`, `f3e559e`, `b38ca5a`, `4b7ec83`, and `4307b8c`. Notification reads/counts are recipient-scoped and later require source-resource readability; account export artifacts have bounded payloads, recipient checks, digest verification and bounded expiry cleanup. The original generic export/backup/restore jobs were explicitly changed from false-success placeholders to failures until executors exist. Confirmed REV-0027 in the generic trash expiry batch: its single UPDATE can be rolled back by the M02 purge guard when an expired media row is present. CI commit `06b9189` briefly left a duplicate `run` key in the workflow and the following `1689b7f` removes it; current HEAD has a single cleanup step. The two Build Report checkpoint commits `66e35a6`/`84d3048` truncate and restore that report; the committed final state is restored. No other issue was confirmed in this batch; no tests or database operations were run.
- M02 registration/album/upload commit audit: reviewed the next 25 commits: `c7dd287`, `d488f9a`, `cfb74bf`, `c6e6f6e`, `370df90`, `387f114`, `4386f6f`, `c9118a8`, `fcfab01`, `f8a889b`, `fa721f0`, `ebd45c8`, `1c99e2b`, `351add9`, `85c39a1`, `d061364`, `2838620`, `4ad6874`, `3d19eaf`, `12d5085`, `2f26255`, `4da3643`, `fe45771`, `3f4e822`, and `f86c48e`. Reviewed registration/list and album ACL paths, explicit-confirmation media copies, immutable upload intents, MIME/size/SHA verification, owner-scoped pending recovery, cancellation/finalization serialization, and duplicate discovery/reuse/separate decisions. Found REV-0028: the retained legacy registration endpoint sends nine SQL placeholders with eight bound values while migration 0086 exposes only an eight-argument function; the separate upload finalizer uses eight arguments. The private Storage retry path verifies exact size/hash before accepting an already-existing object. No tests or database operations were run.
- M02 gallery, previews, metadata commit audit: reviewed the next 25 commits: `8d65cf1`, `088815f`, `88c7f77`, `be67af0`, `96aadb8`, `eb7750b`, `aa192b7`, `54649eb`, `c48d2f3`, `7209752`, `a314cb2`, `46d4cec`, `59d6eb8`, `46170d6`, `dfd8a88`, `0844938`, `17234a6`, `c57f646`, `6b2e643`, `8e4fa2d`, `30a0e57`, `ddf8343`, `f4b2fd0`, `85ed690`, and `e301722`. Duplicate decisions are persisted per owned upload and finalization requires explicit resolution. Gallery and preview sources use logical resource ACLs; preview processing verifies the private object, bounds decoding/resizing, strips metadata, and re-resolves the authorization/binding after processing. Metadata detail/update and edit-context projections remain field-bounded and version/active-Space checked. The expired-session fixture correction and edge-limit assertion are test-only; the merge adds no independent code issue. No new finding from this batch; no tests or database operations were run.
- M02 memory-date, favorites, tags and search commit audit: reviewed the next 25 commits: `314462c`, `69d4c53`, `ef8ef10`, `c141c1d`, `05a5285`, `7f1ff73`, `4dbc7c0`, `58c9d2f`, `9949555`, `471d682`, `68dc0a2`, `eee4a85`, `1f38234`, `3849584`, `c55474d`, `d569448`, `839748d`, `fb062c8`, `6f6777f`, `3362f08`, `256c267`, `39956f2`, `1a9c5b1`, `e19666d`, and `b7ec059`. Memory-date, favorites and tags are versioned and account/resource scoped, with shared writes requiring an active Space edit context; favorites remain actor-private. Gallery search and filters apply current resource ACLs before pagination, and uploader display names are returned only under the profile-field grant. The editor paths retain pending drafts when authorization is rechecked after navigation. No new confirmed finding in these changes; no tests or database operations were run.
- M02 timezone, album filters and membership commit audit: reviewed the next 25 commits: `1a0187f`, `2178658`, `12d53ca`, `cc0c927`, `7087b42`, `ae12e76`, `75a8f33`, `0df8e72`, `30cee5f`, `39a0a3f`, `230c27d`, `9a84dd7`, `1a545a5`, `58506b1`, `1f60b6e`, `65e046f`, `5f0f346`, `b736d10`, `c57287a`, `cd9f558`, `0187142`, `076fa23`, `8dc493c`, `b7e64f4`, and `a7c00b2`. Calendar range filters use explicit account timezones and paired cursor values; readable album filtering is applied in the database query. Album membership writes lock the album aggregate and recheck media/album ACL; editor membership requires the active shared edit context. Album sharing decisions combine the explicit private/share-existing/copy choice with membership insertion under one database transaction and are retryable by a parent command receipt. No additional issue confirmed; no tests or database operations were run.
- M02 album metadata, sharing, trash and library commit audit: reviewed the next 25 commits: `9e84301`, `4ce4fd3`, `778167f`, `3d213a3`, `12df300`, `dbf5f1b`, `bc656e3`, `05b960b`, `c9c7f0d`, `f7e1ff3`, `69ed9da`, `ef02301`, `6fb37e0`, `9adbe3f`, `7a8c9b5`, `c9688dd`, `27841df`, `994f8be`, `3a4e56b`, `739a232`, `7ebc3b3`, `3def40b`, `a912d32`, `3f2848a`, and `a91fc3f`. Repeated share-existing preserves live grants; album title/cover writes use resource locks and version checks. Trash transitions mutate the source album and its membership/grants atomically; restore checks the original retention deadline, while purge removes album-owned links and revokes grants. The later visibility migration keeps expired albums restorable while excluding them from normal visible listings. Album-library ordering/cursors are paired by sort key and ID and the query checks current album readability. The broad format/evidence reconciliation commits contain no separate confirmed runtime defect. No new finding in this batch; no tests or database operations were run.
- M02 album order, capture metadata and gallery action commit audit: reviewed the next 25 commits: `13f55ab`, `a4a3c4c`, `505dfbe`, `bb2fdec`, `aa91161`, `3e1593b`, `9164e0b`, `656420f`, `56bf360`, `eef2cf2`, `d6981cb`, `3617a9c`, `0c82b39`, `faaae1c`, `9f59123`, `029f21e`, `786473c`, `d7924e0`, `3a0ae98`, `a48cc82`, `ca962c8`, `0decbad`, `cf60e56`, `41f7f9c`, and `e1c9632`. Album order uses serialized positions and a versioned reorder command that accepts exactly the readable membership and preserves slots occupied by hidden members. Capture metadata is written only for a completed, non-reused upload and retains provenance/offset constraints; filename metadata is kept separately from display title. Gallery timeline/date sorting pairs its key with the media ID for stable pagination, and bulk selection commands retain per-item failure handling. No new confirmed defect in this batch; no tests or database operations were run.
- M02 bulk gallery, trash, variants and original download commit audit: reviewed the next 25 commits: `4d170ce`, `f76ad5c`, `6fa5b0d`, `f20d98f`, `e636da8`, `e55ae65`, `b70d986`, `2764321`, `f849dad`, `a04151b`, `9c2f92c`, `d0ab9c2`, `c97f8d7`, `1fe3102`, `6d915f2`, `7502cbc`, `10df891`, `d629f1b`, `cc53dbe`, `a46e550`, `6b263a7`, `0347b7f`, `c53668a`, `594e48c`, and `c00d38c`. Bulk selection preserves IDs across result pages and retains failed item state. Media trash soft-deletes the logical resource and restore reactivates it; permanent media purge intentionally remains blocked for dependency review, which is the source of REV-0027. Image-variant recipes and image decode/output sizes are bounded; variant rows do not bind binary objects until finalization, and readable variant/original resolvers use current resource ACLs. Original download rechecks authorization through the binary-delivery boundary. No other confirmed finding in this batch; no tests or database operations were run.
- M02 download grants, storage/picker and export-worker commit audit: reviewed the next 25 commits: `8955efa`, `46c02a0`, `826154c`, `a30ee32`, `bc97a66`, `68eee80`, `59c4374`, `65cc467`, `8ec307a`, `0ed0620`, `1d32c80`, `cbe6c2f`, `ad8b237`, `01c557f`, `e5fec51`, `857a622`, `0a444ef`, `11f13ce`, `b3f4306`, `1a463b7`, `f7e73d8`, `33f5366`, `7ad6e76`, `65b71a6`, and `3fae92f`. Original-download grants are separately explicit; dashboard and picker projections remain owner/ACL filtered. Media export jobs capture logical IDs, and the worker resolves each source under a live lease with current download authorization, records only completed artifacts transactionally, and artifact delivery rechecks authorization and expiry before streaming. Cleanup uses bounded leases, but the production schedule/monitoring remains REV-0015. Dependency CI hotfixes do not affect source behavior. No new confirmed finding in this batch; no tests or database operations were run.
- M02 export cancellation, streaming, library snapshots and cleanup commit audit: reviewed the next 25 commits: `9ccf1ab`, `1c5e969`, `9b5c00c`, `67113c4`, `a229663`, `47d7ef9`, `3341784`, `397a974`, `688d2d5`, `fdaf7b1`, `2985d98`, `6b4ddee`, `7c90818`, `8d24a04`, `9faf9df`, `f12915c`, `b41daed`, `ab27527`, `41c5d8d`, `9cdf97a`, `b7e04bc`, `3142037`, `eeff1bf`, `0952748`, and `c23cf35`. Cancellation clears the active lease and database checks fence completion/removal; streaming keeps source and ZIP memory bounded and reopens integrity-checked private streams. Library export snapshots are paginated and bounded, variant choices are snapshotted and revalidated, expired jobs remain visible, and expired artifact deletion uses database claims before removing bytes. The finalization helper retries exact completion and retains bytes unless the database confirms failure/unreferenced status; REV-0001 remains pending independent worker/database reproduction. Production cleanup scheduling remains REV-0015. No new defect confirmed; no tests or database operations were run.
- M02 export performance/evidence and audit CI commit audit: reviewed the next 25 commits: `04686f0`, `4272398`, `98f85fa`, `8ca758e`, `72bdff5`, `e56c3cd`, `13c6cdf`, `c799563`, `1d1ffbe`, `27fa808`, `d27d35f`, `566149d`, `cfe21fd`, `4430965`, `2b0106d`, `11f2b8c`, `7e6467f`, `c51b141`, `97a74cc`, `6c24acb`, `e7f3cf1`, `e164d0e`, `1f8f462`, `4986565`, and `e07f943`. The benchmark and live integration additions are evidence sources only; they were read statically and not executed. Streaming follow-up keeps bounded chunks, and cancellation tests cover database/Storage winner ordering. The audit scanner's `.env.example` allowance is restricted to two exact non-secret local worker defaults. The E2E teardown change owns a separate temporary Next server process and adds cleanup handling. No new confirmed finding in this batch; no tests or database operations were run.
- Final early-history and M01 first-slice commit audit: reviewed the last 14 commits through boundary `d17dd73`: `83b002a`, `453dc6d`, `a126a4c`, `4e42a4c`, `44b1988`, `c81909f`, `93cfc59`, `c0bbe20`, `cb89656`, `f883479`, `0f010a2`, `b7d535a`, `36b5db4`, and `d17dd73`. Gallery state synchronization fixes retain selected album/favorite state across edits. The first M01 API creates a private Book and opening Page atomically, and list/read functions require current logical-resource readability plus owner/editor scope; the initial responsive library uses the authenticated endpoints. The preceding review boundary begins after this first M01 slice. No new confirmed finding in these changes; no tests or database operations were run.
- Root-to-HEAD cumulative reconciliation: `git diff ae050df..6beebc8` contains 932 changed paths (107,066 insertions and 16 deletions), including 189 committed SQL migrations, app/API/module/server code, CI/configuration, and Knowns/documentation snapshots. Reviewed the migration runner's filename validation, full-name checksum history, and lexicographic ordering against the committed migration set; the duplicate numeric-prefix files remain distinct. Reconciled the final module/API layout and cumulative source boundaries against the commit batches above. `git diff --check ae050df..HEAD` reports only blank lines at EOF in Knowns-generated notes and SQL migrations; no source whitespace error was reported. The commit ledger contains all 439 hashes in `ae050df..d17dd73` with zero missing/extra hashes, and the earlier 58-commit ledger remains complete. No additional confirmed defect emerged from this cumulative pass.
- Scope and evidence boundary: the reviewed Git target is committed HEAD `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`; the worktree contains user edits and untracked migrations, including local fixes for REV-0027/REV-0028. Those edits were preserved and excluded from evidence about committed HEAD. No tests or database operations were run by this review.
- Expanded repository history review is complete for the stated static scope. Existing finding statuses and outstanding product/deployment items remain as recorded in the overview; this review does not mark M01 P0 or the full project complete.

## Current fix verification — 2026-12-04

- Current checkout passed `npm test` (27 files / 121 tests), `npm run test:requirements` (18/18), `npm run lint`, `npm run typecheck`, and `npm run build` (103 generated pages). Static checks for the cleanup runner and `package.json` also passed.
- REV-0016 and REV-0019 are now `VERIFIED_FIXED`. Their shared Photobook E2E directly checks long title/description persistence, whitespace-only rejection without a POST, accessible feedback, and successful creation after valid input. GitHub Quality run `47290330129` for `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` completed successfully, including the named Photobook privacy/responsive E2E step.
- The newer Quality run `47292729554` for `10269a10bf24b850861247fcf34298a7f531838f` was cancelled. At that earlier checkpoint, Docker could not connect to its engine pipe; this limitation was later resolved for local PostgreSQL checks. Browser/E2E and managed production scheduling evidence remain outstanding. REV-0020 remains pending because its deliberate-failure propagation criterion has not been demonstrated.
- REV-0017 is now `VERIFIED_FIXED`: the successful CI run executes the focused worker, requirements, and PostgreSQL regressions for orphan cleanup, committed-part retention, and cancellation cleanup.
- Current counts at that earlier checkpoint: Open Critical 0; Open High 0; Open Medium 1 (REV-0015); Open Low 0; Fixed Pending Review 16; Verified Fixed 9. The latest status reconciliation follows.

## Current fix verification addendum — 2026-12-04

- Started local Docker PostgreSQL and ran `npm run test:db`: 74 integration tests passed against fresh randomized databases. This verifies the current migrations apply and the existing M02 export cleanup, upload, and M01 collaboration regressions pass.
- After adding migration `0191_trash_media_bulk_purge.sql`, `MigrationIntegrationTests.test_album_trash_source_lifecycle` passed against a fresh database. The same expired-item cleanup purges the album while leaving expired media pending dependency review (REV-0027: `VERIFIED_FIXED`).
- `npx vitest run --config vitest.config.mjs src/modules/media-library/media/picker.test.ts` passed 1 file / 3 tests, including exact SQL and bind-value coverage for the fixed eight-argument registration call (REV-0028: `FIXED_PENDING_REVIEW` until an authenticated HTTP regression runs).
- REV-0021 through REV-0026 and REV-0028 remain `FIXED_PENDING_REVIEW`; the 74-test migration suite did not exercise every finding-specific acceptance criterion. REV-0015 remains `OPEN` until a production schedule, monitoring, and retry behavior are configured and verified.
- Current counts: Open Critical 0; Open High 0; Open Medium 1 (REV-0015); Open Low 0; Fixed Pending Review 17; Verified Fixed 10. M01 P0, Stage 05, and the full project remain incomplete.

## Latest finding status reconciliation — 2026-12-04

- Final checkout validation passed: `npm test` (27 files / 122 tests), `npm run test:requirements` (18/18), `npm run lint`, `npm run typecheck`, and `npm run build` (103 pages). `git diff --check` reported no whitespace errors; only Git's standard LF/CRLF conversion warnings appeared.
- The ignored local `.env` has the loopback Storage URL and bounded cleanup batch size configured. Its Storage server token remains empty intentionally: the runner derives a short-lived token only for loopback Storage; a remote deployment must provide its own server token through its secret manager.
- Independently reran the response-loss live artifact regression: `npm run test:m02:artifact-live` passed 3/3, including a real database completion followed by a lost response, exact idempotent retry, and readable artifact retention (REV-0001: `VERIFIED_FIXED`).
- Reran live artifact authorization/revocation, expiry, upload/cancellation winner races, private Storage streaming, Storage race, HTTP/service boundary, and maximum-size concurrent RSS checks. The artifact live suite now has four cases; the expired-artifact case verifies live listing and 404/no-bytes download, and the media-registration case verifies authenticated HTTP + PostgreSQL persistence. Fresh `npm run test:db` passed 76/76 on disposable databases, including migrations 0189–0192. `npm run test:m02:storage-race` passed 2/2; `npm run test:storage` passed 6/6; focused artifact HTTP/service tests passed 6/6; and RSS scenarios passed 2/2. REV-0006, REV-0010, REV-0014, and REV-0028 are `VERIFIED_FIXED`. REV-0008 remains pending because these tests do not establish a managed runtime memory/concurrency limit.
- Reran the M01 database regressions for immutable Published snapshots and access revocation, repeated Page delete/restore history, frozen-Space Editor publish denial, and 1,001-Page reorder. The four focused PostgreSQL tests passed. Reran the realtime revoked-recipient test through `npx vitest run --config vitest.realtime.config.mjs --reporter verbose`; its named live WebSocket case passed. REV-0018, REV-0021, REV-0022, REV-0023, REV-0024, and REV-0025 are `VERIFIED_FIXED`.
- The registration SQL binds eight values for the eight-argument migration function; the picker unit tests pass 3/3 and the authenticated live HTTP route regression passes against PostgreSQL. Migration 0192 adds the missing runtime function grant and `media_register` budget. REV-0028 is `VERIFIED_FIXED`.
- Knowns tasks OS-P6KX1A (Published Reader) and OS-E6ZKM1 (Page Manager) are now `done`; all task acceptance criteria are checked and the latest focused PostgreSQL evidence is recorded in their task notes. OS-DYJP9S realtime collaboration remains in progress while its broader acceptance criteria are still open.
- Current verified findings (24): REV-0001, REV-0002, REV-0003, REV-0005, REV-0006, REV-0009, REV-0010, REV-0011, REV-0012, REV-0013, REV-0014, REV-0016, REV-0017, REV-0018, REV-0019, REV-0020, REV-0021, REV-0022, REV-0023, REV-0024, REV-0025, REV-0026, REV-0027, REV-0028.
- Remaining fixed pending review (3): REV-0004 (production bucket), REV-0007 (supervised worker and production runtime), and REV-0008 (managed runtime memory/concurrency policy). REV-0015 remains `OPEN` because no production scheduler, monitoring, or retry execution is configured.
- Latest counts: Open Critical 0; Open High 0; Open Medium 1 (REV-0015); Open Low 0; Fixed Pending Review 3; Verified Fixed 24. M01 P0, Stage 05, and the full project remain incomplete.

## Incremental Review — 2026-12-08

- Start state: branch `master`, prior review base `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`. The observed HEAD advanced during the review from `58391dba243f76131faa78dfa9cdc3acddd3a687` to `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5`; the final range includes both new commits. Final review target: `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5`, 109 linear commits, no merge commits. During review, user-owned edits in E2E/Advanced Editor files and untracked Knowns task files were preserved and excluded from the committed range. I inspected the visible zoom/pan diff statically and did not identify another confirmed finding; it was not tested.
- Individual commit ledger (short hashes in chronological order, 20-commit batches except the final 9):
  - Review fixes, runtime cleanup, CI failure probe, realtime regression and task closures (20): `a6374cb0`, `5bccf7a1`, `93e36a70`, `e3c6e595`, `589e4db5`, `edfcfa11`, `1211ac03`, `be3a7e36`, `6cb440dc`, `77b2ef8b`, `ee2b1926`, `3fe1aa21`, `ba567731`, `aa75672a`, `a04871c3`, `b2d2ef4c`, `caf11f11`, `bd4e06c3`, `d8ef2413`, `758a1854`.
  - M05 calendar foundation, M02 usage API, M01 media placement/unlink/share and Diary API/editor/media slices (20): `648af912`, `c9d4adc1`, `73a450a9`, `30fac2ea`, `4dc534c7`, `92cfc546`, `bbd7157a`, `0b80af3e`, `cff17257`, `aae77182`, `77ba897e`, `c5f59053`, `719a2fd4`, `103dcd42`, `86f9e0ad`, `3f105918`, `a0955b15`, `bc75303c`, `09d898bd`, `0c75b640`.
  - Diary snapshots, PDF diagnostics/export, Page navigation, geometry, rotation and layer state (20): `70098c55`, `9121660d`, `97bc3028`, `3d5d7438`, `4f594b92`, `ccf8fa03`, `c33db9d0`, `21ff85ee`, `1d29adf4`, `e5d4974a`, `de11bb95`, `8207e32a`, `7eb8532b`, `9ad2c722`, `e9aa2cd7`, `6cdb6524`, `26e9703c`, `557cfb11`, `48a7a795`, `a0d99b1b`.
  - Source organization/formatting, undo/redo, M05 month view and event creation, locator/key regression fixes (20): `713c95d7`, `3e345622`, `243a1c3b`, `635fc958`, `7871fd79`, `6dc84516`, `66130b63`, `c0c203b5`, `da063500`, `385237a1`, `8769c38f`, `bc05752a`, `efae0414`, `dc2da477`, `6e79e61a`, `8357fccb`, `d935848a`, `9ecb8db0`, `90442841`, `70531708`.
  - Photobook text-layer roles/editing/typography, shape, background, layer deletion/restoration and image-crop features (20): `8be66e26`, `152395fc`, `e92883b4`, `fece270b`, `5d4097b6`, `cb0355bb`, `a99997aa`, `c8422aa1`, `1c785465`, `1befa5f6`, `ff561f0c`, `04e578a6`, `d4ad5043`, `0ca463e9`, `212285dc`, `4a24932b`, `35a5012c`, `6d403595`, `b8e1ecc7`, `ada90ffd`.
  - Background/recovery/crop/template creation and current-Page comparison preview (9): `3e30435a`, `839f8f07`, `b11afd67`, `b980a74a`, `bb004fbe`, `2da24164`, `58391dba`, `b8e05de9`, `cef949bd`.
- Review notes: migration 0192 and the M02 service fix address the prior registration bind mismatch and runtime permission/budget requirements; the bounded orphan cleanup runner uses fenced database claims and UUID object keys. M02 usage links recheck source and consumer ACLs, retain independent placements, and avoid binary duplication. M05 creation validates local times against IANA-zone offsets and lists only currently readable events. M01 page image flows enforce explicit source sharing before placement; Diary snapshot links are independent and version-fenced, but the snapshot media branch does not verify destination-audience M02 access (REV-0029). The Diary timeline query has no continuation beyond its first 200 rows (REV-0030). Photobook edit migrations recheck current Book/Page Editor access and expected versions, and add lock/hidden filtering, bounded recovery, crop, layout, and template validation. The template catalog provides ten orientation-tagged templates and server-created Pages; the new comparison remains a summary/standalone preview and does not preview applying a template to the selected Page (REV-0031).
- Refactor review: source moves and route wrappers preserve App Router URLs and align with `Docs/05_OURSPACE_CODE_RULES.md`; the committed Build Report records lint/typecheck and path-reference checks. Cumulative whitespace review found only generated Knowns task EOF blank lines. No tests or database operations were run by this reviewer; I read the Build Report/test additions as supporting evidence but did not treat their claims as a substitute for static source review.
- Findings added: REV-0029 (MEDIUM, OPEN), REV-0030 (MEDIUM, OPEN), and REV-0031 (HIGH, OPEN). Reconciliation counts are now Open Critical 0; Open High 1; Open Medium 3; Open Low 0; Fixed Pending Review 3; Verified Fixed 24. M01 P0 and the overall project remain incomplete.

## Incremental Review — 2026-12-08 (`cef949b..dc68bcd`)

- Workspace: `D:\MinhQuun\Tmp\OurSpace`; branch `master`; reviewed commit `dc68bcd4713b48cdfed46cc8930d9b1b4419791f`.
- Commit coverage: all 28 commits in `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5..dc68bcd4713b48cdfed46cc8930d9b1b4419791f`, with zero merge commits. Reviewed the individual commit list and patches, then reconciled the cumulative diff: 92 paths, 4,887 insertions, 213 deletions. Coverage included the M01 review fixes, Diary audience ACL and cursor pagination, template replacement/recovery, mobile editor controls, Photobook archive/Trash/retention lifecycle, private video upload/playback, HEIC decode/preview/export, cleanup workflow and deployment documentation, E2E/database regressions, and associated reports/tasks.
- Full commit hash ledger, in chronological order:
  - `7a89fe35e8469fd8995af8c0ba12757b7cee5320`
  - `15ec763d8ed5aaf5c166881f366ee6e49147551d`
  - `95119d10ea66978d6400b00e5d63a6597e648639`
  - `d52b6e33088de85908ce8935d35787b89c173ab8`
  - `24d099cd5ea8f6a94653a74b710a5e96e3538cdc`
  - `c7190c5690d17e2d239c8985bef5c0be1acca7d6`
  - `e07e8d073569c70a558654be177c5439c087fd95`
  - `a73f9fa34de6937a0dacb2ad3d258e28095800cc`
  - `f9aa359090c74cf0ed8d253ed220b44e6dd01aec`
  - `3dd28e1625aa72822b149d6994153279f86e4916`
  - `81b361eaa98392b40e1dba399a3a7bcd239660a4`
  - `e237ef69d2a8f0a9042763999074f9b4e27e7293`
  - `6c2b484f4c1217dbcfb54a28fdca39c2bd2747e2`
  - `2225c58abcb9b7b472790cf97e2fb7af846ce83a`
  - `2b9c439d76b953c6a0962edf53f7a4788bc1062a`
  - `17acbdee56a298203920713a2947afbe0bff965b`
  - `9896a628c4a05b0236ddcde800ae4bd416241493`
  - `9a7b56115ac591818a0ea74341216cf7aefe9f69`
  - `3c336a7451d236db62ef5ef47cbe287e44434911`
  - `7135dfd90adf8f0783936615c70a093637b7b48f`
  - `c9ead9ceadc919966dc7767d88b440c5f86a8251`
  - `60154e40b841e2c626e3fe805cc0be0c1c67d1ce`
  - `49ab10d50b275e95db33177ff70e24cebd089957`
  - `00d6d130f4074124671dd06bba66bc54e8510bc8`
  - `de078c83ab8b0b5c69db0f8ae8bc7ae747dd849d`
  - `bec20a95b6e75723a4aaa6ffc6e465a22c4d6eca`
  - `2d2e22396c732a38826d5fe003a9fa2875cd572f`
  - `dc68bcd4713b48cdfed46cc8930d9b1b4419791f`
- Review results: REV-0029 through REV-0031 were checked against their SQL/API/UI implementations and regression code. The Build Report records fresh-PostgreSQL and desktop/mobile E2E evidence; these tests were not rerun during this static review. The M02 cleanup workflow remains disabled absent its explicit environment setting; production secrets, activation, and monitoring remain unverified as tracked under REV-0015. Video delivery buffers up to the configured upload-size limit and does not implement byte ranges, as documented in the Build Report.
- Static resource-limit review identified REV-0032 below. `git diff --check cef949b..dc68bcd` reports only blank lines at EOF in Knowns-generated task Markdown; no product-source whitespace issue was reported.
- Worktree boundary: at final reconciliation, `db/migrations/0227_m01_dependency_safe_purge.sql` had a user-owned modification and `.knowns/tasks/OS-YPHTRP.md` plus its history record were untracked. These were preserved and excluded from committed review coverage. No source, migration, runtime, or test code was changed by this reviewer; only this Findings document was updated. No tests, builds, or database operations were run.
- Coverage statement: all committed history previously recorded through `cef949b` plus these 28 subsequent commits has been reviewed. Uncommitted/untracked worktree content and production deployment evidence are outside this review range.

### REV-0032 — HEIC decoding does not enforce the configured processing timeout

- Stage: Stage 04
- Module: M02 Media Library — HEIC upload and image processing
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/modules/media-library/media/images/decode-heic.server.ts`, `src/modules/media-library/media/images/validate-image.ts`
- Evidence: Fixed in the worktree and verified after the review commit: `decode-heic.server.ts` starts isolated worker-thread work with the input and pixel limit; the worker performs libheif decode/display and PNG encoding. A hard deadline covers waiting for the serialized decoder slot and the worker operation; a timeout terminates the worker. The new stalled-worker regression verifies timeout rejection and termination. The HEIC unit tests passed 6/6, `npm run typecheck`, targeted ESLint, and `npm run build` passed.
- Actual behavior: HEIC decode/display and PNG encoding run in a worker thread. If they exceed `MEDIA_DECODE_TIMEOUT_SECONDS`, the worker is terminated and validation maps the failure to `InvalidMediaError`; the application event loop remains available.
- Expected behavior: The configured processing timeout bounds HEIC decode/display and stops decoder work after the limit, consistent with the other supported image formats.
- Reproduction steps: Run `npm test -- --run src/modules/media-library/media/images/decode-heic.test.ts src/modules/media-library/media/images/validate-image.test.ts`; the stalled-worker regression verifies timeout rejection and actual worker termination, and the fixture test verifies successful HEIC decode.
- Impact: A slow HEIC decode can no longer occupy the server event loop past the configured processing budget.
- Recommended fix: None required for this finding. Keep the worker isolation, hard deadline, worker-termination regression, and existing byte/pixel-limit checks.
- Verification criteria: **Met.** The timeout regression verifies a stalled decoder worker is terminated and the caller rejects at the configured deadline; validation maps decoder failures to `InvalidMediaError`. The real HEIC fixture continues to decode, and byte/pixel bounds remain covered.
- First detected commit: `3c336a7451d236db62ef5ef47cbe287e44434911` (`feat(m02): support HEIC media uploads and previews`)
- Last reviewed commit: `1768f4e18ebd7d1946acdf1a61e9840d2e6bf3af`

## Incremental Review — 2026-12-08 (`dc68bcd..1768f4e`)

- Workspace: `D:\MinhQuun\Tmp\OurSpace`; branch `master`; start status clean. `REVIEW_BASE=dc68bcd4713b48cdfed46cc8930d9b1b4419791f`; `REVIEW_HEAD=1768f4e18ebd7d1946acdf1a61e9840d2e6bf3af`.
- Commit coverage: all 48 commits in the range were reviewed in chronological order; zero merge commits. Cumulative diff: 59 paths, 3,147 insertions, 405 deletions. Reviewed changes include the HEIC worker timeout and active-grant migration fix; Published Reader navigation, canvas layout, PDF rendering/overflow checks, zoom/fullscreen, page flip/spread/thumbnails; migration diagnostics; committed Page and Page-list invalidations; listener reconnect, recipient ACL rechecks and private-page behavior; concurrent canvas layout/transform/state conflicts and retry idempotency; unsaved-text preservation, throttle recovery, and Publish/unload guards. Read the linked M01 acceptance requirements, changed Knowns task notes and relevant Build Report checkpoints. No test, E2E, database, or deployment claim was accepted without checking source/test coverage.
- Full commit hash ledger in chronological order:
  - `3d78de4ddf83764ba601a4bb684e68b4ee917093`
  - `052ffea83e18c2cbf40082fdefc8e86ef6ed3bdd`
  - `d216bac7571f9c164e9b743607921dd28f3a6c08`
  - `4d4211a01765898c85148da25ff6d7a3d0aa7998`
  - `52ca8e331b72b83df77dba109002dd9a7af3199a`
  - `14bc04129598570ead70972eb538e4c1d8447844`
  - `7186f179a8bedfc8d26893b3ddca37a2c598e2ac`
  - `0e160524069cba34955c04f7337126b5fc09f78d`
  - `d6baa9abe0490f052472cf5dd5a855d164456ca3`
  - `39f895a567c2d05de3889e4c8cd8913e16d0b5d0`
  - `649507d75cddcb49a4fa4032a4c73e51029c6bae`
  - `54fc76885f96f17527157cb22608a1e9c35be8f1`
  - `b302e77275093b565cf9ab453a112abcc2ff6639`
  - `f4ef7f9aebde1f146e46678905f248769a75f384`
  - `8911360b7642a1adbdede1642cbc3ac262302dac`
  - `ee775ebb3075da5cbed23635d29a0537dec0d5a7`
  - `90a5eedfe350803cb53e4c1ef5d1caf0ce5b13d4`
  - `a71a2f267c0947336e4b00e9d4dde9b8094a986c`
  - `560c5786c7f6b16a8af024c93bfb3cc552ab0543`
  - `f76063ee59e385f61c4916d5be606c363c568368`
  - `04b9af07e38995cdd965179700437b05ee3a4c41`
  - `1a05d268c1758a819496d3c995e7b1aac7bb470c`
  - `4ef52fb9cb6c13eb2f58a4ca7fa4a2b5d8b834dc`
  - `e7755f017e04b48ad992508c8bbaa18bdde98079`
  - `f5673358118ca0b9d091d2188a775f539828574e`
  - `60e2918c23942fb255e69b1a819b4b1d12dcc0aa`
  - `b78d22bfbcf748fa23bfc7100ac19206ab65635a`
  - `9bc957855187daa05475871f3cf8f496b7c83a9c`
  - `626860d02e58efdfe8714d8b25eec5fa1bf2d330`
  - `8eb20162700641f849ee8049b3e381372edbc624`
  - `22d3d6e57a25e1eeeaa02e2d6d1580b25eb0cd4c`
  - `770fe29835b7a9e57c44186abdfafa27feb85f70`
  - `279ffa7a7fb33628db2ea6c7ba17e3758b19aecb`
  - `ed45a0e9213ca726471182519bf27bf820c23cdf`
  - `33c987678cb939cbb37c434950b24e9f05f66ca6`
  - `5d87616e9b032b54bee4035e6adf1f4dc3401c7a`
  - `1c1714d14249925e8d72ee7c8899fbddb3217063`
  - `1664e7e28db53b5f32dec49b70541e3d5c852a7f`
  - `048f06be8b42c1a012746e88256463b14c5262cf`
  - `a6742e263bb1cbea7592ab2a4786c212ce7b521b`
  - `4ad8d23f5757beea2d8a1262984f2e4409735aa9`
  - `80595de407c3a0ace4d1bb8f9f459f83f35f5dea`
  - `7a95bcd6d1f68c9be5e58797ea2f4e1ca56db5c1`
  - `247cebbc7aea62f9f28437d9cf6d0ce635d66243`
  - `c3979873682c3328062a9db710a8cbe057f5a0cc`
  - `a69b08808226317587537d9c36a4f242244c3ca7`
  - `4d194ee1cb602aa28f61c795cbeb975d697481b2`
  - `1768f4e18ebd7d1946acdf1a61e9840d2e6bf3af`
- Findings and verification: REV-0032 is fixed by `3d78de4`; this review reran its real-fixture and timeout unit cases (2 files / 7 tests passed) and `npm run typecheck` passed. Reader, PDF, authorization/listener and conflict/retry paths were reviewed against source, regression tests and Build Report; no database/E2E tests were rerun. `git diff --check dc68bcd..1768f4e` reports only generated Knowns task Markdown blank lines at EOF. The full task list includes OS-YPHTRP, OS-5GWEE9, OS-AKJX1C, OS-SA01KX, OS-PZPJW0, OS-4EYMVY, OS-TV51ZC, OS-VA4VPP, OS-7MQQC0, OS-QMYJBE, OS-V4PEPA, OS-643XR1, OS-70CH41, OS-FCEFVP, OS-J78ES6, OS-VPECKN, OS-86G1M7, and OS-YJ2YWM.
- Reconciliation: no product-source changes were made. This reviewer changed only this Findings file. At final reconciliation, the only worktree modification is this ledger update. The committed review is complete through `1768f4e`; production evidence for the four pending findings and the remaining M01 P0 are still outside this code-history review.

### REV-0033 — Page navigation can discard an unsaved canvas draft

- Stage: Stage 05
- Module: M01 Photobook — Advanced Editor / Page Manager
- Related Task: OS-VPECKN (pending text draft protection); OS-70CH41 and OS-FCEFVP (canvas conflict protection)
- Related BRD: M01 §§5.8, 5.10, 14.3
- Severity: MEDIUM
- Status: FIXED_PENDING_REVIEW
- Affected files: `src/modules/photobooks/features/books/editor/detail.tsx`, `src/modules/photobooks/features/books/editor/advanced-layout-editor.tsx`
- Evidence: In `detail.tsx`, `onAdvancedEditorDirtyChange` records `advancedEditorDirty.current` (around line 571), and `advanced-layout-editor.tsx` derives dirty state from local, unsubmitted canvas drafts (around lines 311–352). However, Page Manager's `onSelectPage` checks only `collaborationPending.current` (around lines 967–973) before calling `setSelectedPageId`. The Advanced Editor is keyed by the selected Page ID, so switching Pages unmounts its component and discards its local draft state.
- Actual behavior: With an unsaved canvas edit, selecting another Page succeeds because the text-collaboration pending guard is false; the editor unmounts and the local canvas draft is lost. The browser `beforeunload` handler does not run for this in-app navigation.
- Expected behavior: Preserve the canvas draft or block Page switching with an explicit save/discard decision, as the current text-collaboration guard does for pending Yjs changes.
- Reproduction steps: Open a draft Photobook with two Pages, change a canvas element's X/Y value without saving, then select “Mở trang 2 trong trình sửa.” Return to Page 1; the editor draft is gone while the stored Page still has the old value.
- Impact: A normal Page Manager action can silently discard the user's unsaved canvas work.
- Recommended fix: Apply the Advanced Editor dirty state to Page Manager navigation and other state-replacing refresh paths; preserve or explicitly resolve drafts before changing the selected Page.
- Verification criteria: A two-Page regression creates an unsaved canvas layout/text/transform draft, attempts navigation, and confirms the draft is retained or the user explicitly chooses to discard it; a saved draft still permits navigation.
- First detected commit: `1768f4e18ebd7d1946acdf1a61e9840d2e6bf3af` (current implementation review)
- Last reviewed commit: `51eab89a2a8826ae7b865646fe15070d9e686bdb`
- Resolution: The Page Manager selection callback checks `advancedEditorDirty.current` before changing the selected Page and keeps the editor mounted with a clear save-or-revert message. Manual Page selection and template-create auto-selection use that callback. `loadBook` also guards both before fetching and after the response, preventing a remote refresh from replacing a dirty editor.
- Verification: The PB-08 desktop/mobile regression now creates an unsaved X=22 layout draft at 390px, attempts Page 2 navigation, confirms Page 1 and the draft remain, then saves and navigates successfully. The focused Playwright run passed 2/2 on desktop and mobile; lint, typecheck, and the 108-route production build passed on commit `51eab89`.
- Review state: `FIXED_PENDING_REVIEW`; task OS-7HRAJG remains in review pending independent review and CI confirmation.
