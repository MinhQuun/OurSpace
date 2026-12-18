---
id: OS-0MZFMX
title: Stage05.84 — prove concurrent image and text insertion preserves both
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - collaboration
  - acceptance
createdAt: '2026-12-12T04:23:26.482Z'
updatedAt: '2026-12-12T14:26:08.886Z'
completedAt: '2026-12-12T14:26:08.886Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-25
---
# Stage05.84 — prove concurrent image and text insertion preserves both

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Provide direct approved M01 AC25 evidence using two authenticated accounts adding an image and canvas text to the same Page with overlapping drafts, in both commit orders. Exercise real canonical APIs, assert both exact inserted elements persist after reload on desktop/mobile, and fix any uncovered version/conflict handling.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Add two-account browser regression with a ready shared media fixture and actual picker/text controls. Hold outgoing image/text requests until both drafts submit, then force each commit order. Check conflict recovery, two exact elements, one placement/link per command and both browsers after reload. Fix only verified append conflict behavior, run desktop/mobile and independent review.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Added actual two-account image-picker and text-control E2E with both outgoing requests held at same Pageversion, then both commit orders. Before media conflict recovery bothdesktop/mobilefailed waitingimage201; textappend alreadyrebases. page-media place now retries only definitive409 at mosttwice afterauthenticatedcanonicalPage read, newcommandID/sameelementID; no ambiguousresponse or deniedpermissionretry. Strengthened regression asserts first201/second409then201, exact preexistingelements+2new, oneimageusage, reloadbothaccounts. Corrected source plus mainlibrary/resize scenario PASS4/4 in1.1m ondesktop/mobile. Independentreviewpending; uncommitted.

Independent reviewer approved AC25 source/test and independently inspected4/4 passing log. No runtimeAC25defect remains in reviewedchange. Current-source fullfreshM01/CI pending beforefinalacceptance.

Source committed and pushed as b2edd7c79a94ff827aeab4c5c7a8ad634045d3f4; remote SHA verified. Final fresh M01 run on ourspace_stage05_compat_final2 passed24/24 in3.0m (12 per device, two intentional probe skips), including both controlled commit orders and exact rebase command/payload assertions. Lint/typecheck, unit255/255, requirements18/18 and build111 routes passed. Independent source approval recorded; CI692 run48957705976 is queued on exact source.

Committed b2edd7c79a94ff827aeab4c5c7a8ad634045d3f4, verified remote master. Full fresh synthetic M01 suite24/24 (12desktop12mobile,2intentional probes skipped), CI692 run48957705976 SUCCESS all gates incl PostgreSQL/migrations, all M01 browser suites and isolated recovery. AC25 independent source/test review approved. Stage still active due separate text typography AC28 gap; final-source closure deferred.

Individual acceptance against description and plan: controlled same-version image/text requests exercise both real API commit orders; one explicit409 rebase preserves element identity and all fields with a fresh command ID, while ambiguous/denied responses do not retry automatically. Exact prior elements plus one new image/text and one image usage survive canonical reload in both account contexts. Independent reviewer approved; fresh full24/24 and committed-source CI692 SUCCESS on b2edd7c provide desktop/mobile gates. Fixture mocks preview PNG display only; mutation/authorization/storage registry APIs remain real. AC25 task fulfilled; separate text AC28 and final Stage05 audit remain open.
<!-- SECTION:NOTES:END -->

