---
id: OS-A4YB69
title: M02 — Include authorized metadata in export packages (REV-0011)
status: in-progress
priority: high
labels:
  - stage04
  - m02
  - export
  - p0
  - review-rev-0011
  - authorization
createdAt: '2026-12-02T02:15:29.299Z'
updatedAt: '2026-12-02T02:15:36.420Z'
timeSpent: 0
parent: OS-XH806W
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D14
  - AC-M02-55
---
# M02 — Include authorized metadata in export packages (REV-0011)

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Fix the open M02 export metadata finding. Include album title, source-linked media tags, and user-assigned memory dates in the standalone manifest only when the current actor remains authorized. Re-read Docs/04_OURSPACE_REVIEW_FINDINGS.md before review-driven changes and leave independent-review status pending.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 The worker source resolver returns media memory dates/tags and includes an album title only while the export actor has current read access to that album.
- [ ] #2 The ZIP manifest includes stable media and album source IDs, names, dates, tags, MIME type, sizes, archive paths, and package counts without exposing unauthorized metadata.
- [ ] #3 Lint, typecheck, build, relevant automated tests, PostgreSQL migration/ACL integration, diff review, and secret scan pass; commit is pushed and Build Report records evidence.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Reconcile REV-0011 with M02 BRD 13.2 and current actor metadata/album ACL rules. 2. Extend the worker-only source projection without granting direct table reads. 3. Add metadata to the ZIP manifest and tests for source identity, tags, memory date, album title, and suppressed unauthorized album metadata. 4. Run lint, typecheck, build, Vitest, Python requirements, and fresh PostgreSQL integration; inspect diff/secrets. 5. Update Build Report and push one focused commit; keep finding pending independent review.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Starting implementation after re-reading Docs/04_OURSPACE_REVIEW_FINDINGS.md REV-0011 and M02 BRD section 13.2. A worker-only projection and manifest v2 are implemented locally; tests are in progress. Do not mark REV-0011 verified until independent review.
<!-- SECTION:NOTES:END -->

