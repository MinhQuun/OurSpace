---
id: OS-XCVFE0
title: Stage04 — Versioned album media reorder command
status: done
priority: medium
labels:
  - stage04
  - m02
  - database
  - reorder
createdAt: '2026-12-01T09:30:40.740Z'
updatedAt: '2026-12-01T09:38:41.567Z'
completedAt: '2026-12-01T09:38:41.567Z'
timeSpent: 0
---
# Stage04 — Versioned album media reorder command

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the PostgreSQL aggregate command for manual album order without revealing memberships for media the actor cannot read. Reorder the exact currently readable member set; retain hidden member slots/order, and authorize through the album edit context. Scope: database command only; HTTP/UI follow as separate slices.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Exact retries succeed once; changed reuse and stale version conflict without changing order, album identity, or media.
- [ ] #2 Audit/outbox and real PostgreSQL tests prove owner/editor ACL, membership preservation, concurrent membership serialization, and stale denial.
- [ ] #3 Reorder accepts the exact readable album member set once each; unreadable member positions and identities remain unchanged and are not exposed.
- [ ] #4 Exact retries succeed once; changed reuse and stale version conflict without changing order, album identity, or media.
- [ ] #5 Audit/outbox and real PostgreSQL tests prove owner/editor ACL, membership preservation, concurrent membership serialization, and stale denial.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add a security-definer reorder function that calls lock_album_edit, verifies p_version and exact set/cardinality of p_media_ids, handles command receipts/fingerprint before stale checks for exact retry, updates positions atomically, bumps album revision, and writes one audit/outbox event. Add database integration for invalid sets, owner/editor, retry conflicts, stale versions, and membership races. Run migration/checksum, relevant PostgreSQL tests, lint/typecheck/build; then commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Pushed bb2fdec8de171a5ad8e7dac1d3a9bd364f4b237c; exact origin/master SHA verified. Database command integration PASS 10.011s, migration checksums/provision/runtime EXECUTE verified; lint/typecheck/build PASS. HTTP/UI remain separate follow-up.
<!-- SECTION:NOTES:END -->

