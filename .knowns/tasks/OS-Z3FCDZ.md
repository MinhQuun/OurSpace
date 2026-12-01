---
id: OS-Z3FCDZ
title: Stage04 - Advisory media metadata edit context
status: done
priority: medium
labels: []
createdAt: '2026-11-26T15:35:44.526Z'
updatedAt: '2026-11-26T15:39:10.501Z'
completedAt: '2026-11-26T15:39:10.501Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Advisory media metadata edit context

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Return safe edit context with detail: private owner null-space or active shared owner/editor Space. No context for viewer, frozen, inaccessible or revoked; writes still reauthorize.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Detail edit context matches private owner vs active shared owner/editor, no grants inferred from role alone.
- [x] #2 DB tests prove viewer/private/foreign/frozen/revoked/session exclusions and valid Space IDs.
- [x] #3 Lint/typecheck/migration/provision/build/real HTTP pass; backend mutation still authoritative.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Separate read-only capability function, scalar JSON context in same metadata query snapshot; explicit runtime grant and lifecycle tests. Context contains only usable Space ID, no account info.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
85ed690335f4bf35c1c5c8d15002e507051f1d4d pushed, remote equal. Lint/typecheck/migrate/provision/build PASS; PG1/1PASS13.010s context lifecycle; actual HTTP1/1PASS22.3s. Next metadata edit form. UI hint not authorization ticket.
<!-- SECTION:NOTES:END -->

