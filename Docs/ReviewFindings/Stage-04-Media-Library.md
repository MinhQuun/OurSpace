# Review Findings — Stage 04 — Media Library

**31/12/2026 · Stage 15 · EXTERNAL_BLOCKED** · [Các phép thử local và SHA](../BuildReports/Stage-15-Deployment-Handoff.md) · [Từng task, review và bằng chứng còn thiếu](../ReviewFindings/Stage-15-Deployment-Audit.md) · [Quyền SQL và quy trình](../BuildReports/Stage-15-Operations-Runbook.md#sql). Chưa có quyền chạy trên đích. Lịch gần nhất đã kiểm [#71](https://github.com/MinhQuun/OurSpace/actions/runs/52880541803) bị bỏ qua. Cả năm task M02 còn todo, REV-0004/0007/0008/0015 giữ FIXED_PENDING_REVIEW. Giữ tắt export production.

**Stage 04 · DONE · 04.148** · Source 04.147 đã push và đối chiếu với origin/master tại `6d67fe34ed31efb4d74e4f8399be08deb45d7413`. [Quality #810](https://github.com/MinhQuun/OurSpace/actions/runs/52659498702) lần 1 đạt 9/9 trong 12 phút 04 giây. Ba reviewer chấp nhận implementation M02. Export production vẫn bị chặn.

## Kết quả chấm lại 04.147

[Ba kết luận độc lập](History/2026-12-30.md) trên `6d67fe34ed31efb4d74e4f8399be08deb45d7413` xác nhận các phần implementation của 18 finding gốc và 6 điểm M02-REV-01…06. 14 REV giữ VERIFIED_FIXED, 4 REV giữ FIXED_PENDING_REVIEW đối với vận hành. Không chuyển lỗi chức năng sang Stage 15. [Lệnh, kết quả và điều kiện chặn bật export](../BuildReports/Stage-04-Media-Library.md).

04.146 · PUSHED `8f6c558bfcc90d8005e16dae2e459a2737ad4154` · HEAD và origin/master trùng. [Quality #809](https://github.com/MinhQuun/OurSpace/actions/runs/52646411414) PASS 9/9 (14m11s). Independent review kết luận `CHANGES_REQUIRED` (`M02-REV-01..06`).

04.145 · PUSHED `b0d39b83ad2cd36882c2d36943820f3d1ee4cb95` · HEAD và GitHub master trùng khi đối chiếu. Kiểm tra Gallery, Viewer và recovery tiếp nối tại 04.146–04.147.

## 04.146 · Phân định trách nhiệm

**Quyết định PO ngày 30/12/2026**. PO phê duyệt bằng văn bản trong phiên nghiệm thu việc tách riêng vận hành production sau khi reviewer độc lập xác nhận chức năng, bảo mật, ACL, integrity và hồi quy M02. Không miễn P0. Không cho phép deploy, billing, cloud, dữ liệu thật hoặc kích hoạt cleanup. Bốn finding giữ FIXED_PENDING_REVIEW ở tiêu chí gốc. Production EXTERNAL_BLOCKED, chưa được xác minh. Cả năm task sau phải đạt trước khi bật export production.

| Finding MEDIUM | Trách nhiệm Stage 15 | Knowns TODO |
|---|---|---|
| REV-0004 | Provision hai bucket private và probe upload, hash, deny, delete tại đích | [OS-4G1B04](../../.knowns/tasks/OS-4G1B04.md) |
| REV-0007 | Worker do host quản lý, restart, health và xoay token | [OS-X1B120](../../.knowns/tasks/OS-X1B120.md) |
| REV-0008 | Đo RSS trên host, giới hạn RAM và concurrency một replica | [OS-VA3EQ0](../../.knowns/tasks/OS-VA3EQ0.md) |
| REV-0015 | Bằng chứng lịch thật, quyền và dọn đúng đối tượng | [OS-0JGV3C](../../.knowns/tasks/OS-0JGV3C.md) |
| REV-0007, REV-0015 | Quan sát, thông báo lỗi và chứng minh retry vận hành | [OS-WHNT83](../../.knowns/tasks/OS-WHNT83.md) |

[Đánh giá riêng từng finding và giới hạn bằng chứng](History/2026-12-30.md) · [Số đo và mã nguồn](../BuildReports/Stage-04-Media-Library.md). Các điều kiện lịch sử dưới đây được giữ nguyên.

## Tái kiểm tra 04.145

[Review ngày 30/12](History/2026-12-30.md) và [bằng chứng hiện hành](../BuildReports/Stage-04-Media-Library.md). Đường dẫn m02 trong lịch sử tương ứng media-library hiện tại. Giữ nguyên 14 VERIFIED_FIXED và 4 FIXED_PENDING_REVIEW cho đến khi reviewer kết luận theo tiêu chí gốc hoặc PO duyệt tách phạm vi. Bằng chứng chạy local và Quality không xác nhận production.

Chỉ mục trạng thái: [04_OURSPACE_REVIEW_FINDINGS.md](../04_OURSPACE_REVIEW_FINDINGS.md).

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
