---
id: OS-M6MYQQ
title: Stage04 — Unlink a Photobook Page image without deleting M02 source
status: done
priority: high
labels:
  - stage04
  - m01
  - m02
  - p0
  - media-unlink
  - authorization
createdAt: '2026-12-05T14:17:57.659Z'
updatedAt: '2026-12-05T14:31:07.296Z'
completedAt: '2026-12-05T14:31:07.296Z'
timeSpent: 0
parent: OS-K2QJN7
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M02-42
  - PB-09
---
# Stage04 — Unlink a Photobook Page image without deleting M02 source

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add a version-fenced M01 Page image removal command that atomically removes only the Page image element and revokes its exact M02 usage link. Preserve the source Media/Variant, other placements, idempotency, current Owner/Editor ACL, and M02 read ACL on every subsequent image fetch. Cover desktop/mobile unlink and reload.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An Owner or Editor can remove one Page image with a version-fenced, confirmed command; replay is idempotent, altered payload conflicts, and current Book/Page ACL is enforced.
- [x] #2 Removal atomically revokes only the matching M02 M01/photobook_page usage link and removes that image element; source Media/Variant, original binary, and other placements remain unchanged.
- [x] #3 M02 exposes a consumer-scoped unlink contract that rechecks current consumer write permission, including private-Page Editor rules, and can unlink safely if the source is already trashed or unavailable.
- [x] #4 Page rendering accepts a null Variant ID by using the current-ACL protected M02 preview endpoint; non-null variants continue through the protected variant endpoint and show an unavailable placeholder after revoke/trash.
- [x] #5 Fresh PostgreSQL tests cover successful/replayed/conflicting unlink, unauthorized and stale writes, exact-link revoke, source/other-placement preservation, and authenticated desktop/mobile unlink plus reload.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Completed 2026-12-05. Added migration 0198 for current-consumer ACL and atomic consumer-scoped unlink, version-fenced M01 service/API/route, and accessible image removal with protected preview fallback for nullable variants. The source and other placements are retained. Fresh isolated PostgreSQL test passed replay/conflict/stale, outsider denial, private Page Editor authorization, source trashed before unlink, exact usage revocation and binary retention. Vitest 31 files/147 tests, lint, typecheck, requirements 18/18, production build (105 pages), and authenticated Photobook desktop/mobile E2E passed (4 passed, 2 intentional probe skips).
<!-- SECTION:NOTES:END -->

