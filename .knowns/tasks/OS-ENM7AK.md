---
id: OS-ENM7AK
title: Stage04 - Media tag storage and private projection
status: done
priority: medium
labels: []
createdAt: '2026-11-27T06:34:30.216Z'
updatedAt: '2026-11-27T13:25:21.119Z'
completedAt: '2026-11-27T13:25:21.119Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Media tag storage and private projection

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M02 ENT06/07, D09/D10: reusable owner-scoped tags and media memberships, ACL-only read, shared copy independent membership snapshot. No global tag suggestions or counts.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Reusable owner-scoped tags attach many-to-many; empty/duplicate values rejected.
- [x] #2 Tag read requires media ACL; shared copy snapshots memberships independently.
- [x] #3 Lint/typecheck/migrate/provision and database lifecycle pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
RLS tables tags and media_tags, owner-scoped exact values, per-media ACL projection, copy membership snapshot. Extend real sharing lifecycle to test private tag hiding, reuse uniqueness, copy independence and revocation. Commands/UI/search follow separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
38495846e6dc59def7af5802017e50ba788251f7 pushed remote SHA exact verified. Prior lint/typecheck/migrate/provision and PG lifecycle PASS32.108s; unchanged code recovered after usage-limit blocked commit. BuildReport Task04.55.
<!-- SECTION:NOTES:END -->

