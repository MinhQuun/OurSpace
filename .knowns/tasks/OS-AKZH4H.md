---
id: OS-AKZH4H
title: Stage05.83 — preserve compatible concurrent color and resize edits
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - collaboration
  - acceptance
createdAt: '2026-12-12T04:20:02.250Z'
updatedAt: '2026-12-12T23:07:13.206Z'
completedAt: '2026-12-12T23:07:13.206Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-28
---
# Stage05.83 — preserve compatible concurrent color and resize edits

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Verify approved M01 AC28 against actual two-account desktop/mobile editor. Current shape-style save uses stale Page version when peer resizes while local color draft defers refresh, so it returns409. Implement property-aware canonical preflight/rebase without overwriting a conflicting peer style, preserve stable retries, and prove both style-then-layout and layout-then-style orderings.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Both desktop/mobile save a color draft after peer resize, preserving exact peer geometry and local color.
- [x] #2 Both desktop/mobile save resize after peer color, preserving both properties.
- [x] #3 A peer style change is not silently overwritten; ambiguous retry retains exact command identity and payload.
- [x] #4 Source and new regression receive independent review and current-source validation.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Extend existing shape safeguards to text typography: retain original typography baseline and sent flag; canonical preflight under live lease before first dispatch; rebase only when typography unchanged, retain exact sent request for ambiguous retry. Add browser regression for both color/resize orders, committed-but-lost retry and conflicting peer color. Confirm red, implement, validate source plus full gates, independent reviewer and final CI.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Reproduced both desktop/mobile failure with overlapping color and resize drafts: current source returned503 at the stale style write (DatabaseUnavailableError conflict was unmapped). Added canonical style-property baseline check under a live lease and version rebase only before first dispatch; retained exact sent command for receipt replay. Fixed service error mapping with3 sanitized-error unit cases. Initial corrected both-order desktop/mobile scenario passed2/2; service43/43 and targetedlint/build pass. Strengthened retry/peer-style-negative assertions now running. Source uncommitted; no final acceptance yet.

Strengthened AC28 regression completed: desktop/mobile2/2 in29.9s. Both commit orders preserve exact color+geometry; style-first includes actual committed response replaced by503 then retry with identical command payload/newlease; peer-color conflict sends no PATCH and retains local draft. Service43/43; build and targetedlint pass. Independent follow-up agent failed before reviewing due workspace-credit error; no approval for these changes is claimed. Prior fullDB f1fec2a log completed104/104 in1401.088s and bothWebSocket probes pass. CI691 onf1 laterfailedPhotobookE2E; failureinvestigation ongoing.

Separate reviewer /root/stage05_complete_review approved currentAC28diff after inspecting source/guarded2/2log and sanitizedserviceerror mapping. Reviewer independently verified browser.newContext inherits project device options from installedPlaywright, so mobilecases are valid. Criterion4 awaiting committed-source fullgates/CI.

Independent reviewer identified remaining AC28 text typography-color/resize gap at b2edd7c: source submits stale pageVersion, and service does not map sanitized conflict reasons. Shape evidence remains valid but does not prove all supported element types. CI692 (48957705976) on b2edd7c completed success including full gates and recovery; local committed recovery also passed2/2 (71 tables,8 assets,257 migrations). Reopening for text-specific baseline/rebase/exact retry protections and both-order/conflicting-color desktop/mobile regressions.

Typography regression reproduced real desktop503 after peer resize; mobile red run timed out earlier at shape layout, so no typography-specific mobile red claim. Three sanitized typography error unit cases failed before correction and all46 service tests pass after correction. Baseline/rebase/exact-retry implementation independently approved; reviewer requested lease-release and canonical-refresh synchronization improvements in tests, now applied. Build, targetedlint/typecheck passed; corrected browser run in progress.

Trace diagnosed mobiletools overlay intercepting Canvas text click at conflicting-color selection. Test now selects exact text element through ordinary layer-list button (no forced events); independent reviewer approved this and all release/canonical synchronization waits. Corrected desktop/mobile compatibility suite PASS2/2 in32.2s: both shape and textcolor/resize commit orders, exact committed503 retries withfreshlease and peercolor protection. Fullunit258/258, requirements18/18, lint/typecheck/build pass. Independent source/test approval received. Fresh fullM01 on new ourspace_stage05_typography_final running; final committed-source CI still required forAC4.

Source committed/pushed as99224cd588afa5985f491ac6f929409de18624f4; remoteSHAverified. FreshfullM01 onnewourspace_stage05_typography_final PASS24/24 in2.7m (12desktop12mobile,2intentionalprobeskipped). Unit258/258, requirements18/18, lint/typecheck/build and4fileheuristicscan pass. Reviewerapproved runtime andsynchronization. DedicatedcommittedrecoveryPASS2/2 in5.0s,71tables8assets257migrations; sanitizedStage-05-Recovery-99224cd.json. CI693 run48986129464 confirmedin_progressonexactSHA;AC4awaitingterminalCI.

Final individual acceptance on99224cd588afa5985f491ac6f929409de18624f4, remoteverified: independent reviewer approved committed typography+shape compatibility protections and final UI tests; freshfullM01 24/24 in2.7m, isolatedrecovery2/2, unit258/258, requirements18/18, lint/typecheck/build passed. Reviewer independently verified exact-sourceCI693 run48986129464 SUCCESS allgates. All4criteria fulfilled for compatible color/resize, peerstyle conflict and exactsent retry onbothdevices. Broader newly identified P0 gaps remain separate tasks and prevent Stage05DONE.
<!-- SECTION:NOTES:END -->

