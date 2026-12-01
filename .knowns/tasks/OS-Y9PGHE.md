---
id: OS-Y9PGHE
title: Stage04 — Keep expired Trash entries visible until purged
status: done
priority: medium
labels: []
createdAt: '2026-12-01T00:05:11.259Z'
updatedAt: '2026-12-01T00:08:54.342Z'
completedAt: '2026-12-01T00:08:54.342Z'
timeSpent: 0
---
# Stage04 — Keep expired Trash entries visible until purged

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Task04.107: expired entries currently excluded by list SQL, making cleanup UI unreachable; cleanup also clears unexpired rows. Include owner expired trashed entries, disable expired restore and reload authoritative list after cleanup.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 List includes own expired trashed entries without exposing other owners.
- [x] #2 Cleanup removes expired albums while retaining visible restorable albums; expired Restore disabled.
- [x] #3 Real desktop/mobile mixed-deadline album test passes.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add migration replacing list predicate only; keep authorization. Reload after cleanup instead of clearing all items; synchronous cleanup guard and result count validation. Test two real albums with different deadlines, then migration/lint/typecheck/build/E2E and commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Commitc9688dd63f33bdd2c4bd56637608c94fd37c5b2c pushed and remote SHA verified. Migration/lint/typecheck/build PASS; desktop/mobile E2E2/2 PASS5.2s including foreign expired entry hidden/unaffected and surviving album restore. Diff/secret clean.
<!-- SECTION:NOTES:END -->

