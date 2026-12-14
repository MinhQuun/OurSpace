---
id: OS-MDQ9DK
title: Stage05.86 — implement canvas element copy paste and duplicate
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - clipboard
createdAt: '2026-12-12T14:37:13.663Z'
updatedAt: '2026-12-14T02:24:38.754Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §6.5
  - AC-16
  - AC-21
  - AC-72
---
# Stage05.86 — implement canvas element copy paste and duplicate

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Final independent audit at99224cd found approved M01 §2.4/PB-05/§6.5 core element copy/paste/duplicate absent; only Page duplication exists. Implement real authorized element duplication and an explicit copy/paste workflow preserving supported content, layout/style and linked-media authorization, stable new identity/idempotent retry, concurrency and publication isolation. Do not substitute Page duplication for element tools.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Advanced UI copies, pastes and duplicates supported text/image/sticker/shape elements with new stable IDs and preserved supported content/style/layout on desktop/mobile.
- [ ] #2 Server commands reauthorize source/destination and linked media, prevent unauthorized cross-Page copying and retain exact idempotency under retry/concurrent changes.
- [ ] #3 Personal Undo/Redo reverses only the inserted element without changing source elements or peer changes; published snapshots and original media remain unchanged.
- [ ] #4 Fresh PostgreSQL allow/deny/idempotency tests, authenticated desktop/mobile browser scenarios, required gates and independent review pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect existing Page duplication, element insertion/lease/history and media-sharing contracts. Implement server-owned source snapshot copying with explicit confirmed destination and source version fencing, fresh target ID/receipt, media ACL/link validation. Add a session-local structured element clipboard using source IDs/version (no raw secrets/system clipboard), explicit Copy/Paste/Duplicate controls and safe history for inserted target. Cover all supported types, real UI cross-Page copy, denied destination/source/media, same-command retry and peer preservation, then gates/review/commit.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Broader review confirmed additional image styling, selection presence, Simple slot replacement, arbitrary-text collaboration and personal-history gaps. Implement image styling before copying so copied elements preserve the complete supported property set. Clipboard scope remains required; no reduction to Page duplication or same-Page-only substitute.

Starting after image appearance source commit9bf4c43 and evidence checkpoint71bb528 pushed; CI694 is running on71bb528. Preserve full existing copy/paste/duplicate AC and plan, including cross-Page authorization and inserted-element personal history.

Uncommitted first backend slice: migration0258 copies source-owned element payload with current source/destination editor checks, source/destination version fences, current media/audience checks (including destination owner), deterministic lock order, stable target/receipt, usage link and published-to-Draft isolation. Service/HTTP route enforces strict reference-only input and error mapping. First fresh DB test1/1 in26.751s covers4types/properties, exact replay, changed retry/duplicate target, stale versions, outsider/expired session, source duplicate-ID denial and same-Page duplicate; service/HTTP81/81, typecheck/lint/build pass. Expanded media/revoke/concurrency tests, UI clipboard, personal history and final review/gates remain pending; no AC accepted.

2026-12-13 backend review correction: source-index fallback geometry now materialized for absent/invalid layouts, with all four types covered; authority publication call corrected to five arguments. Fresh DB properties+authority PASS2/2 60.444s (.local/stage05-copy-db-reviewed.log); real overlapping exact retries/opposite-direction/session-expiry waits PASS1/1 28.222s (.local/stage05-copy-concurrency-db.log). Independent stage05_complete_review inspected code/logs and confirms both findings resolved, no remaining scoped backend blocker. Expiry evidence is text copying, Page snapshots and copy/receipt/audit/outbox, not blanket media-state coverage. UI clipboard controls now being implemented; history/E2E/final gates remain outstanding. No AC checked.

2026-12-14: Copy/Duplicate/reference clipboard UI across Pages and dedicated actor-owned copy Undo/Redo implemented in uncommitted source. Fresh history DB1/1 PASS34.164s (all four types, own locked copy, locked peer, exact replay, stale state, original media/source/publication preservation). Expanded authority+leasedDeleteRestore2/2 PASS32.436s satisfies independent review requests: destination owner can lease present copy but not copier's absent ID; copier still reads its image but Redo denied if destination owner loses grant. Shared locked-state/delete-recovery2/2 PASS18.762s after local Docker daemon restart. Authenticated history E2E desktop/mobile2/2 PASS10.8s includes four-type Undo/Redo and exact lost-response Undo retry. Boundaries83/83, fullunit268/268, requirements18/18, lint/typecheck/build pass. Full DB and full fresh M01 E2E running; whole UI/source review, recovery/commit/exact-source CI still required. No Copy AC accepted yet. Image task separately accepted at ac9d5c7/CI695.

2026-12-14 verification: complete synthetic PostgreSQL integration suite PASS110/110 in24.5m (.local/stage05-copy-full-db.log), including all three copy tests and legacy M01 regressions. Full focused M01 browser suite with new Copy spec PASS27/28: Canvas Copy/Undo/Redo PASS desktop+mobile, Photobook/Diary/sharing cases passed except one mobile PDF print assertion whose diagnostic proves endpoint was throttled (429 budget exhausted); the exact same mobile privacy/PDF case reran alone PASS1/1 in27.6s and completed actual PDF plus revoked-reader denial (.local/stage05-copy-pdf-retry.log). This suite transient failure remains recorded, no false green claim. Recovery drill passed2/2 desktop/mobile restoring72 tables,8 assets,260 migrations (.local/stage05-copy-recovery.log), but is precommit and must rerun after commit. Independent reviewer approved source/UI, desktop screenshot and scoped DB/history/access tests; explicitly did not browser-test dirty blocking/discard. Full unit268/268, requirements18/18, boundaries83/83, lint/typecheck/build pass. Copy task not closed pending commit, postcommit recovery and exact-source CI.
<!-- SECTION:NOTES:END -->

