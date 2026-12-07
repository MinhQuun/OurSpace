---
id: OS-JQ7BGK
title: Stage05.17 — M01 permission-filtered Photobook PDF export
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - pdf
  - authorization
  - mobile
  - e2e
createdAt: '2026-12-06T04:43:02.740Z'
updatedAt: '2026-12-06T06:21:12.373Z'
completedAt: '2026-12-06T06:21:07.955Z'
timeSpent: 5822
parent: OS-P6KX1A
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D05
  - AC-47
  - AC-64
  - AC-65
  - AC-66
  - AC-67
---
# Stage05.17 — M01 permission-filtered Photobook PDF export

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement a real export path based on the approved PB-13 PDF requirements: choose the authorized representation already exposed to the actor (Owner/Editor current Draft or Viewer/Commenter Published snapshot), render all readable ordered Pages with Book orientation and supported text/media, preserve current per-Page and media ACL filtering, surface export warnings/failures, and make the resulting document saveable as PDF on desktop and mobile. Do not claim P0-M01-09 complete until output-content, permission, failure, and responsive browser evidence pass.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Only the authenticated actor-scoped Book projection is used: Owners/Editors may export their readable Draft; Viewer/Commenter receives Published only. Direct unauthorized Book access returns no document content or metadata.
- [x] #2 The export renders Pages in stable authorized order, applies Book portrait/landscape dimensions, includes supported text and readable media through protected M02 endpoints, and omits private/unavailable Page or media data after current permission checks.
- [x] #3 Before export, the UI identifies unresolved/unavailable media and layout/quality warnings, explains that downloaded PDFs cannot be revoked, and reports load/export failure without presenting a partial artifact as successful; retry is possible.
- [x] #4 Desktop and mobile browser coverage exercises generated PDF page count/order/orientation and private Page/media exclusion for independently authenticated actors, plus stale/revoked access and failure/retry behavior.
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented permission-filtered PDF preview/export UI and browser generation path. Validated local lint, typecheck, build, 156 unit tests, 18 requirement tests, and desktop/mobile Playwright flow including generated PDF page count/order/orientation and private Page exclusion. Remaining acceptance evidence: browser exercise of access revocation between prepare/print and explicit media failure/retry scenario; product warning for layout/quality is generic preview guidance rather than measured clipping/font/resolution diagnostics. Do not mark this task done until those are implemented/tested. The screenshot's failed audit run is historical (run 46770591709, checked out master 1d32c80 on Dec 1): current package.json and lock have ws 8.23.1, and GitHub quality run 47609084956 for current base 70098c55 is successful.

Pushed implementation/test checkpoint commit 9121660d05d650976702676cc1dd8effcf20c309 to origin/master (git push returned success; local tracking ref advanced). Final targeted Playwright rerun passed desktop/mobile (2/2), including actual PDF bytes/page count/order/orientation, private Page omission, image 403/network failure with retry, and revocation between preparation and print. Lint, typecheck, production build, Vitest 156/156, and requirements 18/18 passed. Keep task in progress: add an explicit independent-actor private-media exclusion assertion and measured layout/quality diagnostics before marking done.



2026-12-06 follow-up checkpoint: Added test coverage for an Editor/Viewer encountering a private M02 media element, explicit media grant, and media access remaining blocked until grant; retained revocation-before-print coverage. Implemented print-area clone measurement using A4 inner dimensions; measured low-resolution source images (<1200x900) and overflow warning, with overflow blocking print. Validation: lint, typecheck, build (107 static pages), Vitest 33 files/156 tests, requirements 18/18 passed. Browser acceptance remains unverified: local existing DB migration aborts on checksum drift at 0161; after applying the current manager function solely for diagnosis the M02 placement route returned 503; fresh DB E2E session fixture remained unauthenticated. Do not check any AC or mark done. Code checkpoint 3d5d7438d93da115f169a9308c32c2b5cec6ec88 pushed to origin/master; report update follows as separate commit.



2026-12-06 completion evidence: fixed PDF preview images so permission-verified preparation switches them to eager loading, and constrained rendered images to their page slot; layout measurement retains the actual flex page layout. On a fresh migrated local DB with `db:seed` and `db:runtime`, the full photobook creation/export E2E passed desktop and mobile (2/2). It exercised authenticated actor projection, private Page exclusion, private media denial for Editor/Viewer until explicit grant, measured long-content overflow and low-resolution warning, retry after image failure, actual PDF bytes/page count/order/orientation, and Book grant revocation between prepare and print. Checks passed: `npm run lint`, `npm run typecheck`, `npm run build` (107 static pages), `npm test` (33 files/156 tests), `npm run test:requirements` (18/18), `git diff --check`. Commit ccf8fa037ee89924d93439cfe4406a3a4ec94076 pushed to origin/master and confirmed through GitHub API. The old default DB still has a migration-checksum mismatch; the passing E2E used a separate clean local DB, which was temporary and removed after the run. This closes Stage05.17 only; Stage05 and the STAGE 00–15 Goal remain in progress.
<!-- SECTION:NOTES:END -->

