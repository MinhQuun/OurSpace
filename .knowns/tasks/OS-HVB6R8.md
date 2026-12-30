---
id: OS-HVB6R8
title: Stage04 — Add selected Gallery media to an album
status: done
priority: high
labels:
  - stage04
  - m02
  - gallery
  - bulk-actions
  - album-membership
createdAt: '2026-12-01T13:28:55.714Z'
updatedAt: '2026-12-30T00:24:54.884Z'
completedAt: '2026-12-01T13:38:32.297Z'
timeSpent: 0
fulfills:
  - P0-M02-02
  - BRD M02 ML-02
  - AC-M02-18
  - AC-M02-47
  - AC-M02-60
  - AC-M02-61
---
# Stage04 — Add selected Gallery media to an album

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Extend the Gallery multi-selection workflow with a real Add to Album action. Use the existing album library and versioned membership API; validate target edit access per media item, retain one-item successes when another fails, show per-media result names, and retry only failed memberships using stable command IDs. Preserve original media and existing memberships. Selection continues to be limited to currently loaded ACL-filtered results. Cover desktop/mobile and real PostgreSQL/HTTP behavior; lint, typecheck, build, report, commit and push.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Gallery loads only albums the current account can edit, with explicit pagination, and allows adding selected ACL-filtered media to the chosen target.
- [x] #2 Private add preserves current source visibility. Shared album options explicitly choose Keep Private, Share Existing, or Shared Copy; sharing modes require explicit per-batch confirmation and use the existing versioned server decision contract per media.
- [x] #3 A failed membership/copy does not undo successful media; report names failed media and retain only those for retry using the original command ID. Successful existing media remains unchanged.
- [x] #4 PostgreSQL-backed desktop/mobile browser tests verify private membership, shared-copy confirmation and persistence, partial failure, retrying only failed items with the same command ID, and preservation of source assets; lint, typecheck, build pass.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented and pushed in 41f7f9c6f6a29d4c25dbbc4ff38f67facf1c3910; Build Report checkpoint e1c96328736d0a49938cfe203461481a9f289a12 pushed and exact origin/master SHA verified. PostgreSQL-backed desktop/mobile E2E 2/2 PASS: private album membership, shared-copy decision + explicit confirmation, partial error, same-command retry only for failed media, and source asset preservation. Lint/typecheck/build/diff-check PASS. Global select-all across unloaded result pages remains a separate follow-up.

Đối chiếu gallery/bulk-selection.spec.ts và albums/sharing.spec.ts với bằng chứng gốc. Album có quyền sửa, thêm private, xác nhận chia sẻ, giữ source, retry đúng command khi lỗi một phần trên desktop và mobile.
<!-- SECTION:NOTES:END -->

