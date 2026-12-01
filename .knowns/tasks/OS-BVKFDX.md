---
id: OS-BVKFDX
title: Stage04 - Real upload service with private Storage finalization
status: done
priority: medium
labels: []
createdAt: '2026-11-25T14:22:01.194Z'
updatedAt: '2026-11-26T01:26:47.876Z'
completedAt: '2026-11-26T01:26:47.876Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Real upload service with private Storage finalization

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owned intent is checked before decoding or Storage; validated original bytes are written and finalized once.
- [x] #2 Real PostgreSQL and Supabase Storage prove successful upload retry foreign denial corruption denial and session revocation during upload.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add typed server-only service and explicit lifecycle grants; exercise real dependencies with synthetic PNG. HTTP and other format decoders remain next tasks.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Recovered and pushed ebd45c8c9fda307a02b6a8404bb614e79a9fcf3f; remote equal. Fresh lint/typecheck PASS; actual DB/Storage integration5/5 PASS1.49s. HTTP and remaining formats next.
<!-- SECTION:NOTES:END -->

