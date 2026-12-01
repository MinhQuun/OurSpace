---
id: OS-86SFG5
title: Stage04 - Media memory date storage and copy preservation
status: done
priority: medium
labels: []
createdAt: '2026-11-27T00:13:59.351Z'
updatedAt: '2026-11-27T00:19:32.464Z'
completedAt: '2026-11-27T00:19:32.464Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Media memory date storage and copy preservation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Nullable calendar memory date independent of upload/capture timestamps; provenance for assignment; safe ACL read; shared copies snapshot date independently. No invented dates or timezone conversion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Unknown memory date stays null; explicit calendar day requires provenance and is not converted by session timezone.
- [x] #2 Shared copy snapshots source date/provenance without live inheritance; source changes/trash do not change copy date.
- [x] #3 ACL read denies foreign/revoked sessions; database integration/migration/provision/lint/typecheck pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Nullable date/provenance columns, fixed-format ACL read function and copy insertion trigger; test null, invalid provenance, timezone independence and logical copy lifecycle. UI/write command follows separately.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Committed/pushed c141c1de4af5052918d4fa01e7aca4017e8ec9a5; origin/master exact SHA verified. Lint/typecheck/migrate/provision and PostgreSQL lifecycle test PASS22.995s. Report Task04.45. Next authenticated versioned memory-date command then HTTP/UI.
<!-- SECTION:NOTES:END -->

