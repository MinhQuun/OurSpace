---
id: OS-C2Y8JS
title: Stage05.89 — complete Photobook library discovery and Book duplication
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:07:57.494Z'
updatedAt: '2026-12-21T01:24:03.678Z'
completedAt: '2026-12-21T01:24:03.678Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 PB-01
---
# Stage05.89 — complete Photobook library discovery and Book duplication

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
PB-01 §5.3 requires search, sorting, Book duplication and authorized card metadata. Current PhotobookLibrary only filters categories; Page duplication is not Book duplication. Implement real authorized discovery and whole-Book duplication preserving independent IDs, content/assets and safe defaults. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Photobook Library combines search, All/My Books/Shared/Draft/Published/Archived filters, and deterministic sort by updated, created, or title, operating only on server-authorized library rows.
- [x] #2 Cards expose only authorized PB-01 metadata, including the current user's readable Page count and Book state; unauthorized/private Draft data is not returned to viewers.
- [x] #3 An authorized Owner or Editor can duplicate a Book into a new Private Draft owned by the actor; the duplicate has independent Book/Page/element identities and preserves readable content, layout, and currently authorized media without copying source grants or immutable publication history.
- [x] #4 Duplicate is version-fenced and idempotent; current source access and media ACL are checked transactionally, response-loss retry returns the same new Book, and denied/revoked/stale requests create no partial or duplicate Book.
- [x] #5 Synthetic PostgreSQL/API allow-deny and retry tests plus authenticated desktop/mobile library E2E pass; independent review and exact-source Quality CI pass before closure.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Implement discovery in the existing authorized library response: combine PB-01 filters with client-side search and deterministic sort over only rows already returned by the permission-filtered list function, and add safe Book-card metadata.
2. Implement an owner/editor-authorized, version-fenced, idempotent whole-Book duplicate command through the existing Photobook service/HTTP adapter and a new PostgreSQL function. Copy only source content the actor can currently read, allocate independent Book/Page/element identities, preserve usable authorized media references and layout, create a private Draft owned by the actor, and copy no grants or Published snapshots.
3. Add denial/revocation/media-ACL, independent-identity, content-preservation, and retry coverage to PostgreSQL/API tests; add authenticated desktop/mobile search/sort/duplicate E2E.
4. Read the relevant installed Next.js guides before route changes, keep entrypoints thin, run focused and full gates on synthetic data, then obtain independent review and exact-source CI before closing.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-18 local synthetic evidence: OS-C2Y8JS implementation now covers server-authorized library discovery/search/sort, safe owner/page metadata with a fallback display name when no profile exists, and actor-owned private Book duplication. `npx vitest run src/modules/photobooks/service.test.ts src/server/photobooks/photobook-http.test.ts` passed 92/92; `MigrationIntegrationTests.test_authorized_discovery_and_duplicate` passed 1/1 against synthetic PostgreSQL, including content/layout preservation, idempotent replay, inaccessible-media denial, stranger denial, stale-version denial, and revoked-source replay denial. Authenticated library and private Publish/Reader/PDF flows passed desktop/mobile 4/4 on `ourspace_stage05_library6`. An earlier mobile run produced one non-reproducible 409 during Canvas delete; the mobile flow then passed isolated 1/1 and the combined rerun passed 4/4. Quality #712 failed on older source `6a273dcb` at the private-Publish presence gate; a local collaboration-presence fix now reports actual unsaved Yjs edits rather than transient `connecting` status, and the full local privacy flow passed on desktop/mobile. Independent review and exact-source CI for current source remain pending; AC5 and task closure remain open.



2026-12-18 final Quality evidence: GitHub Actions Quality #713 (run 50225250062) completed SUCCESS via workflow_dispatch on exact source/test SHA 36bcf1b4e65fc916534a52997d66f4160ccd8953. The verify job confirms all gates passed, including Photobook privacy/responsive E2E, full PostgreSQL integration, unit, requirements, lint, typecheck and build. This supplies the exact-source CI criterion for the 36bcf1b4 code tree. AC5 and task remain in progress pending independently reviewable approval evidence for this task; later uncommitted theme changes are outside this run.

Independent read-only review on exact source 7234373a accepted library search, sorting and private duplication. The PostgreSQL discovery/duplicate regression, authenticated desktop/mobile library scenario, 92/92 service/HTTP tests and Quality #728 passed. Remaining AC satisfied.
<!-- SECTION:NOTES:END -->

