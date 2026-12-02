---
id: OS-1QSXJJ
title: Fix database CI Storage bootstrap
status: done
priority: medium
labels:
  - ci
  - storage
  - m02
createdAt: '2026-12-01T23:46:33.147Z'
updatedAt: '2026-12-02T00:19:49.839Z'
completedAt: '2026-12-01T23:47:35.037Z'
timeSpent: 0
---
# Fix database CI Storage bootstrap

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
The database integration test writes private media bytes to the `media` Storage bucket, but the quality workflow does not start the isolated Storage service or provision that bucket.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect the local Storage provisioning script and quality workflow. Add idempotent private `media` bucket provisioning to Storage startup, start Storage before database integration tests, and stop it during cleanup. Validate script behavior where possible and run the requested database test.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Updated scripts/local_storage.py to idempotently verify/create the private media bucket after starting the isolated Storage service. Updated .github/workflows/quality.yml to start Storage before test:database and stop it in always() cleanup. Validation: Python syntax compilation passed; npm run test:database passed 8/8 locally. The local Docker daemon could not be inspected due to Windows access denial, so container bootstrap itself was not exercised in this environment.

Follow-up CI log showed Supabase Storage returns HTTP 400 (rather than 404) for GET /bucket/media when the bucket is absent. Updated provisioning to attempt POST /bucket first, and on HTTPError verify the bucket by GET; reject unless the returned bucket is private. Revalidated Python syntax and npm run test:database (8/8).

Follow-up log showed create-bucket response omits the `public` property, so validating the create response directly failed despite successful creation. Provisioning now always fetches bucket details after the create attempt and validates the returned private flag. Python syntax and database suite rechecked: 8/8.
<!-- SECTION:NOTES:END -->

