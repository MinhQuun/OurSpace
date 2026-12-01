---
id: OS-SNNZ29
title: Stage04 - Owned upload reservations and atomic finalization
status: done
priority: medium
labels: []
createdAt: '2026-11-25T14:17:07.684Z'
updatedAt: '2026-11-25T14:19:26.646Z'
completedAt: '2026-11-25T14:19:26.646Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Owned upload reservations and atomic finalization

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Upload intent has server-generated storage key, live owner-only access and idempotent creation.
- [x] #2 Finalization requires matching verified metadata and creates one private media atomically under concurrent retries.
- [x] #3 Real DB rejects foreign/revoked access and changed retries; lint/typecheck and commit/push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add forced-RLS upload intent and security-definer lifecycle; do not grant raw registration to runtime. Validate with real PostgreSQL concurrency and rollback tests before HTTP integration.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Pushed f8a889b4df75004a1c487933f5f72cb23862166e; remote equal. DB1/1 8.315s, lint/typecheck/migration/checksum PASS. No runtime grant until actual-byte validation.
<!-- SECTION:NOTES:END -->

