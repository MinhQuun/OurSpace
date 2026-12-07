---
id: OS-QD7TG6
title: Stage05.15 — M01 Diary media picker and media-only Publish UI
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - diary
  - media
  - gallery
  - ui
  - e2e
createdAt: '2026-12-06T03:05:32.427Z'
updatedAt: '2026-12-06T03:41:52.638Z'
completedAt: '2026-12-06T03:41:52.638Z'
timeSpent: 0
spec: Docs/02_OURSPACE_SOURCE_ARCHIVE/Docs/OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md
fulfills:
  - BR-DI-003
  - BR-DI-004
  - DI-02
  - AC-52
  - D09
---
# Stage05.15 — M01 Diary media picker and media-only Publish UI

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Integrate M02's real ACL-filtered media picker and usage-link API into the responsive private Diary timeline/editor. Show currently readable attached media, attach through the version-fenced Diary API, and unlink only a Diary usage reference. Media-only drafts must publish through the current version-aware command. Preserve current owner-only privacy and draft conflict recovery. Add authenticated desktop/mobile browser coverage backed by randomized PostgreSQL, using actual M02 media and variant reads; no mock or placeholder for P0 behavior.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Diary editor offers the actual authenticated M02 picker with search/pagination and shows only source media currently readable by the owner; no mock media.
- [x] #2 Owner can attach an M02 media/ready variant and see it in Diary detail; entry version advances and the UI tracks the returned version.
- [x] #3 Owner can unlink an attachment after explicit confirmation; only the Diary usage reference is revoked while M02 source media, variants, and binary remain unchanged.
- [x] #4 Media-only draft can publish without text; a draft with neither meaningful text nor readable media stays unpublished. Diary remains private to the owner.
- [x] #5 Fresh randomized PostgreSQL plus authenticated desktop/mobile browser tests cover picker attach/publish/unlink, source retention, outsider privacy, revoked/deleted source filtering, and stale-version conflict retention/reload.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented the authenticated M02 picker in Diary with search/pagination, image preview, version-fenced attach/unlink, explicit unlink confirmation, and media-only Publish. Actual uploaded PNG E2E covers picker read, attach version advance, media-only publish, stale attach conflict with retained text and explicit reload, unlink with original binary retention, source soft-delete filtering, and partner denial. Verification: focused randomized PostgreSQL Diary media contract 1/1; desktop/mobile Playwright 2/2 on fresh migrated/seeded disposable DB; lint/typecheck; Vitest 33 files / 156 tests; requirements 18/18; production build 107 routes; diff check clean. Local disposable E2E DB was created for this task and will be removed. No production config/data used.
<!-- SECTION:NOTES:END -->

