---
id: OS-QHVKE9
title: Stage05.87 — implement image opacity and border frame properties
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - canvas
  - image-style
createdAt: '2026-12-12T14:37:17.446Z'
updatedAt: '2026-12-14T01:42:15.723Z'
completedAt: '2026-12-14T01:42:15.723Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §6.4
  - AC-16
  - AC-17
  - AC-64
  - AC-72
---
# Stage05.87 — implement image opacity and border frame properties

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Independent source/rendering audit at99224cd confirms approved M01 §6.4 Image Properties (basic opacity, border/frame) missing: current properties and editor/Reader/PDF rendering apply style only to shapes. Implement authorized leased image-style edits, preserve asset references/crop/layout/concurrent compatible edits, and consistently render saved opacity/border/frame in Advanced/Simple/Reader/PDF.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Image opacity and basic border/frame can be edited and persist without changing media identity, crop or geometry.
- [x] #2 Editor, Simple rendering, Published Reader and actual PDF consistently display supported image styling; selection controls remain usable when opacity is zero.
- [x] #3 Only authorized, unlocked image targets with a live session-bound lease can mutate; exact retries, conflicts, compatible peer geometry and safe personal Undo/Redo are protected.
- [x] #4 Fresh PostgreSQL negatives/receipt replay, service/parser/render tests, authenticated desktop/mobile scenarios and independent review pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add a constrained image-style command with current session/element lease, page version, receipt, audit/outbox and unchanged media links. Reuse validated image style parsing/rendering across editor/Reader/PDF with an inner visual frame so opacity cannot hide selection controls. Add property draft/preflight/retry and personal style history with guarded compare/rebase. Test real image bothdevices, publishedsnapshot/PDF, zeroopacitycontrols, concurrency and negativeauthorization; run gates and review.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-13 worktree checkpoint: image-style migration0257/service/HTTP/UI/save/retry and per-property history implemented (uncommitted). Focused parser/history8 and service47 pass; fresh PostgreSQL test_m01_image_style_is_leased_idempotent_and_property_scoped PASS incl lease/session/receipt/value/duplicate-ID/locked-target negatives, media usage and peer geometry preservation. Reviewer found3 UI issues (unsaved draft lost by history; no pending resolution; confirmed style reverts while unrelated draft defers refresh); fixes added and typecheck passes, awaiting browser coverage/re-review. Task remains in-progress; no AC checked yet.

Focused authenticated image-style E2E passed desktop/mobile2/2 in10.7s (same account with separate session for compatible geometry command). Extended actual PDF check then exposed existing print regression: @media print .page width:auto + centered document shrinks absolute-only canvas to width0, producing blank PDF despite page-count checks. Reproduced with computed .page/.canvasFrame width0 and visible opacity.7 image clipped. Fixed print page width100%; build passes, extended PDF/Reader/pending-removal verification running. Reviewer verified prior3 draft/history fixes; task remains unaccepted.

Independent reviewer stage05_complete_review granted source approval after inspecting final peer-conflict2/2, blocked session/lease expiry rollback tests and explicit CI file inclusion. Reviewer visually rendered both retained desktop/mobile PDFs and confirmed identical visible styled frame with no zero-width clipping. Full fresh M01 on ourspace_stage05_image_style_final is running; commit/exact-source CI remain pending. Local full lint/typecheck/build passed; unit264/264 and requirements18/18. No Stage05 completion claimed.

Source committed as9bf4c43d072ac69258bcc4a5601d2f756e469a15 (19 M01 files only, no M05 changes staged). Fresh full M0126/26 in3.1m (13/device;2intentional probes skipped), final Reader unavailable-placeholder regression2/2 in19.9s after final rebuild. Reviewer approved final conditional and independently confirmed full suite. Local lint/typecheck/build passed, unit264/264, requirements18/18, both new DB tests passed; current worktree heuristic scan110paths findings[]. Committed-source recovery running; push/CI and final task acceptance pending.

Committed-source recovery at 9bf4c43 passed 2/2 in 5.3s, desktop/mobile, restoring 71 tables, 8 actual assets and 258 migrations. Sanitized evidence: Docs/BuildReports/Stage-05-Recovery-9bf4c43.json; local log .local/stage05-image-style-recovery.log. Task remains in-review pending exact checkpoint CI and independent confirmation.

Checkpoint71bb528786f71fb7567f61ddcafbacdd131344fd was pushed and remote SHA verified. CI694/run49067176505 ended FAILURE: lint/typecheck/unit/requirements/build/full PostgreSQL passed, then Photobook 19passed/1failed/2intentional skips. Mobile library PDF print did not invoke window.print (photobook.spec.ts2091); later Diary/recovery/sharing gates skipped. Reviewer independently confirmed source9bf4c43, final Reader2/2 and recovery2/2 with all10 hashes. Task stays in-review pending diagnosis/correction and successful exact-source CI. Automatic approval review reported workspace out of credits during subsequent copy-task code-edit and Docker test, so those operations did not execute.

Independent CI694 diagnosis confirms print marker failure but no retained trace/error-context. Strong candidate is final PDF authorization GET exhausting the synthetic owner read budget; unproven until response capture. Plan: assert final GET and expose response/feedback diagnostics, preserve final authorization check, correct 429/503 UI classification, rerun authenticated library desktop/mobile. Tool review access resumed; copy PostgreSQL test is live separately.

Reviewer approved final PDF follow-up (3 source/test files): distinguish429/503 from authorization revocation, desktop/mobile transient-failure recovery2/2 in24.2s, failure-time response/feedback diagnostics. Mobile library rerun1/1 in1.2m; original CI694 cause remains unproven. Scoped commitac9d5c7c8c70590f2c3b407172fe4c0d3bbbb6dd pushed, remote verified, CI695 run49123816818 dispatched on exact source. Copy backend remains uncommitted and excluded.

2026-12-14 final individual acceptance: exact HEAD and origin/master ac9d5c7c8c70590f2c3b407172fe4c0d3bbbb6dd verified; CI695/run49123816818 SUCCESS. Independent reviewer stage05_complete_review inspected commit-filtered run, job151110927190 and logs: all substantive gates success, unit264/requirements18/fullDB106/Photobook20 plus2 intentional probes skipped/Diary4/recovery2 (71 tables,8 assets,258 migrations)/sharing2/later auth gates. Reviewer explicitly ACCEPTED AC1 property persistence; AC2 Advanced/Simple/Published Reader/actualPDF including zero-opacity controls; AC3 live lease/authorization/replay/conflicts/compatible geometry/personal history; AC4 negative DB, parser/service/render, both-device and independent review evidence. Source/physical PDF/Reader/recovery prior approvals retained. Original CI694 root cause remains unproven; follow-up transient-error handling and diagnostics are verified. This closes only image appearance; Stage05 and uncommitted Copy task remain incomplete.
<!-- SECTION:NOTES:END -->

