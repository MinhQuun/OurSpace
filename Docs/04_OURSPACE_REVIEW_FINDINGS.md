# OUR SPACE — INDEPENDENT REVIEW FINDINGS

## Review Overview

- Last reviewed commit: `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe` (`docs: record CI and M02 worker checkpoints`)
- Last review timestamp: 2026-12-02 (Asia/Saigon)
- Current stage: Stage 04 — M02 Media Library; export worker implementation in progress
- Overall assessment: One medium severity artifact durability finding is open in the uncommitted export-worker slice. The active task is incomplete and its uncommitted implementation has not been validated; this is not a Stage 04 or M02 P0 acceptance.
- Open Critical: 0
- Open High: 0
- Open Medium: 1
- Open Low: 0

## Findings

### REV-0001 — Ambiguous finalization response can delete a completed export artifact

- Stage: Stage 04
- Module: M02 Media Library — Export
- Related Task: OS-XH806W
- Related BRD: M02 BRD, section 13.2 (Export)
- Related Decision / AC: AC-M02-54, AC-M02-56
- Severity: MEDIUM
- Status: OPEN
- Affected files: `src/modules/m02/media/export-worker.server.ts`, `db/migrations/0164_m02_media_export_artifacts.sql`
- Evidence: `export-worker.server.ts:130-143` uploads the artifact and then calls `complete_media_export_job`; `export-worker.server.ts:146-151` removes the uploaded object on any thrown error. Migration `0164_m02_media_export_artifacts.sql:128-132` inserts the artifact row and marks the job `completed` in the completion function.
- Actual behavior: If PostgreSQL commits the completion function but the client loses the response (for example, a connection interruption after commit), the query rejects and enters the catch block. The catch block deletes the artifact object even though the committed job is `completed` and its artifact row points to that object. The follow-up failure update cannot change a completed job, leaving a completed export that cannot be downloaded.
- Expected behavior: An ambiguous completion result must not delete an object that may already be referenced by a committed completed job. Reconcile the job/artifact state or use an idempotent finalization and cleanup protocol before removal.
- Reproduction steps: With a test database and private Storage, allow `complete_media_export_job` to commit, then simulate dropping the database response before the worker receives it. Observe that the catch path removes the object while the database row remains completed.
- Impact: A transient database/network failure can permanently break a successfully completed export and leave inconsistent artifact state.
- Recommended fix: On a finalization error, query authoritative job/artifact state using a fresh connection and delete only when the object is proven unreferenced; alternatively implement an idempotent pending-artifact/reconciliation lifecycle so cleanup cannot race a committed completion.
- Verification criteria: Add a worker integration test that simulates a lost completion response after commit and proves the referenced object remains available, the job/artifact state is consistent, and retry/reconciliation is safe.
- First detected commit: Worktree based on `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe` (finding is in uncommitted changes)
- Last reviewed commit: `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe`

## Review Checkpoint — 2026-12-02

- Knowns task `OS-XH806W` is active: “M02 — Generate private media export artifacts with execution-time ACL checks.” Its three acceptance criteria remain unchecked.
- Build Report’s latest checkpoint records the preceding worker-lease/source-ACL slice as pushed, while artifact generation, final delivery ACL checks, and UI remain open.
- Git HEAD was `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe`. The working tree contained an unrelated modified file `src/server/private-storage.server.ts` and untracked worker implementation files `db/migrations/0164_m02_media_export_artifacts.sql`, `src/modules/m02/media/export-worker.server.ts`, `src/modules/m02/media/zip-archive.ts`, and `src/modules/m02/media/zip-archive.test.ts`.
- Static review covered the active worker, ZIP builder, current storage read/remove path, migration 0164, the existing lease migration, runtime function allowlist, and M02 BRD export requirements (section 13.2; AC-M02-54 and AC-M02-56). The ZIP builder validates entry paths and duplicate names and bounds archive size. The storage read path checks byte length and SHA-256. SQL worker functions require an active lease and recheck current media download rights before source resolution and artifact completion; artifact lookup rechecks current download rights before returning storage coordinates.
- No tests, app processes, database operations, or migrations were run because the active developer task was still being edited and the handoff requires static-only review when the active work cannot be determined safely.
- Next review should inspect the completed worker and authenticated artifact-delivery path, then verify the task’s requested ACL revocation, length/hash, progress, retry, cleanup, and private-storage cases after the implementation checkpoint is stable.

## Follow-up Static Review — 2026-12-02

- HEAD remains `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe`; the active task is still in progress. The working tree now also contains modified `scripts/integration_db.py`, `scripts/local_storage.py`, and `scripts/provision_runtime.py` alongside the previously observed export-worker changes.
- REV-0001 was identified in the worker's finalization/cleanup path. The database completion function inserts the artifact row and completes the job in one transaction. If that transaction commits but its response is lost, `processNext` enters the generic catch and removes the uploaded object, leaving the committed job completed with a missing artifact.
- No execution checks were run while these changes remained uncommitted. The worker and authenticated artifact-delivery path remain incomplete and require a stable checkpoint for runtime verification.
