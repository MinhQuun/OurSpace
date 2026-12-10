# Review Findings — Stage 03 — Shared Platform

Chỉ mục trạng thái: [04_OURSPACE_REVIEW_FINDINGS.md](../04_OURSPACE_REVIEW_FINDINGS.md).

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
