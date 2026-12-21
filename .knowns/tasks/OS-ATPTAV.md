---
id: OS-ATPTAV
title: Stage05.95 — complete safe personal Undo for all core canvas changes
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:11.537Z'
updatedAt: '2026-12-21T01:23:56.900Z'
completedAt: '2026-12-21T01:23:56.900Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-21
  - AC-32
  - M01 §8.8
---
# Stage05.95 — complete safe personal Undo for all core canvas changes

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §§6.5/8.8 PB07 AC21 requires safe personal undo. Current CanvasHistoryKind only covers layout/transform/state/crop/delete. Add creation, text/typography/style/background histories while preserving peer edits, idempotent retry and deleted-target recovery; integrate newly added element operations. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Each session can undo and redo typography, shape style, sticker replacement and page backgrounds through authorized versioned commands. Unrelated collaborator fields are preserved.
- [x] #2 Undo and redo creation or deletion of supported core elements with correct identity, order, media usage and provenance. Refuse unsafe reversal after another session changes the target.
- [x] #3 Retain the exact command on ambiguous transport errors. Reject stale, unauthorized or deleted targets with a clear recovery path, protect local drafts and preserve existing layout, transform, state, crop, copy, image style and collaborative text histories.
- [x] #4 Authenticated two-session desktop/mobile, API and PostgreSQL evidence proves safe propagation, conflicts, replay and revocation on final source. Independent review and Quality pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
PB-07 §6.5 and §8.8, AC-21. Keep per-editor-session history. Use existing authenticated Page and lease commands for undo and redo, preflight the specific fields affected, retain the original command and expected version on lost responses, and reject changed, deleted or unauthorized targets. First cover typography, shape style, sticker replacement and background (including M02 rechecks). Then support added elements and deletion by checking exact stored payloads and using authorized delete and restore receipts. Verify cross-tab propagation, concurrent field preservation, stale rejection, lost response replay, reload boundaries, text-specific Undo and the existing core operations on desktop and mobile. Independent review and final-source Quality are required.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
OS-ATPTAV local only over `a11ec892`. Added personal history for typography, shape style, sticker replacement and backgrounds using the existing versioned endpoints and field-specific comparisons. Intermediate browser checks caught case differences between HTML hex colors and stored uppercase values for shape fill and pattern backgrounds. Corrected both comparisons. Four focused unit tests and the authenticated two-session scenario passed on desktop and mobile (2/2). During forced response loss the same command ID replayed with only one version increment, a peer edit blocked stale reversal and reload cleared local history. Two sessions of one account were used. Creation/deletion, additional ACL cases, broader regressions, independent review and exact-source CI remain open. This work is excluded from the PB-01/03 presentation milestone.

OS-ATPTAV working tree over a66f6cc7. Typecheck and production build passed. Focused Vitest 8/8 passed for appearance and layer history, including version-specific capture, changed payloads, moved or missing layers and required receipts. Two authenticated desktop/mobile appearance runs passed on this build. The new creation and deletion browser checks, independent review and final CI remain open.

Local OS-ATPTAV over a66f6cc7. Both authenticated sessions observed the expected changes on desktop and mobile. Undo removed only the newly added sticker, shape or text, Redo restored the exact payload and order. Dropping a successful delete response and retrying used the original command ID, incremented the Page version once and restored the original content on Undo. Focused browser runs 2/2, lint, typecheck, build, 288 unit tests, 18 requirements and repository audit passed. Full M01 on a fresh synthetic database is running. Quality #724 is pending behind #723. Review, media and denial cases remain open.

OS-ATPTAV AC1 verified locally on the Canvas build over a66f6cc7. Fresh authenticated M01 passed 20 desktop and 20 mobile cases, two CI-only probes skipped. AC-40 delivered 40/40 within two seconds per browser, p95 198.29 ms desktop and 216.62 ms mobile. A separate strengthened Owner/Editor test then passed 2/2. Owner Undo refused to delete a new shape after the Editor changed its fill. Revoking the Editor after lease acquisition but before Undo reached the API denied the write and preserved both content and Page version. Prettier checks passed for six editor sources after formatting. Rebuilding for the complete two-account regression. Image placement history, independent review and exact-source CI remain open.

OS-ATPTAV AC2–3, PB-07 §§6.5/8.8, AC-21/32. Keep image removal on the M02 unlink path. Save the exact server payload and ordinal with the existing actor-bound 30-minute recovery row, restore only under the current lease after rechecking Page, media, variant and readership, and re-register one active usage in the same transaction. Record successful picker commands in the existing Page-local history. Refuse changed or locked images and preserve originals and existing grants. Test denial after access revocation, retries, payload order, active usage counts, source bytes, and desktop/mobile integration before acceptance.

OS-ATPTAV over a66f6cc7 through migration 0280. Formatting of six source files, lint, typecheck, 288/288 unit, 18/18 requirements, history scan and production build passed. Fresh M01 finished in 4.7 minutes with 20 desktop and 20 mobile passes including Owner/Editor Undo, revocation after lease acquisition, lost response replay and stale creation refusal. The two CI failure propagation probes were skipped locally. AC-40 delivered 40/40 within two seconds for each browser (p95 107.02 ms desktop, 211.21 ms mobile). Independent review and exact-source Quality remain pending. Separate local media recovery work on migration 0281 is excluded. Its first integration run denied the revoked audience but the historical count assertion failed after a second unlink of the same image. Rechecking by placement.

Separate uncommitted migration 0281 and test. PostgreSQL passed the page-media lifecycle integration on a fresh database in 17.474 seconds. The first image has two revoked links because it was restored once then removed again. The second has one. No active usage remains. The test checks both counts by placement, exact payload and order, unchanged source, single active usage after replay, rejection of another actor and revocation of reader access. Picker integration, the full database suite, review and exact-source CI remain pending. The PB-07 appearance and layer commit excludes the SQL and database test.

Verified ab48b051dc30cf5c13cc5853f3a3114689201fe0 on HEAD, origin/master and GitHub master. Read back the feat(m01) subject, Stage 05.95 and Related mapping against history and verified all 19 committed paths including the five reports. Local 288 unit, 18 requirements and 40 authenticated M01 cases passed, two CI-only probes skipped. Quality #723 is running and #724 pending in the same concurrency group. Dispatch for ab48b051 waits for #724 to start to preserve its pending run. No task or finding closed. Migration 0281 remains local.

OS-ATPTAV working tree over ab48b051. Connected image placement and removal to per-Page Canvas history. The authenticated shared-copy and original-image picker scenarios passed 2/2 on desktop/mobile after a production build. A dropped unlink response replayed the same command. Restoration preserved original order, variant, copy provenance, privacy of the source and one active usage per placement. Migration 0281 remains local. Full PostgreSQL, M01, independent review and exact-source CI still pending.

Quality #723 passed on a11ec89271714f9fd5a7467a9e407e412d2dc881, including PostgreSQL, M01 authenticated browser checks and recovery. Quality #724 is running on a66f6cc7fb7cab9bb213ccedecefa6e2804940c6. Quality #725 dispatched on master via ego-browser, pending on ab48b051dc30cf5c13cc5853f3a3114689201fe0. Local 0281 is excluded from these runs. No finding or task closed.

On local 0281 the first fresh M01 suite passed 38, failed 2 and skipped the two CI-only probes. Desktop and mobile failed the same image-style recovery assertion. An actor can now obtain a recovery lease for a removed image. The pending style command incorrectly treated this lease as proof that the image was still present. Recheck the live Page before resending, retain the original command and unrelated drafts, and explicitly verify the removed target receives no second style write. No changes to acceptance or finding status.

OS-ATPTAV local source over ab48b051 with migration 0281. After a fresh build both image-style regression cases and both image picker cases passed (4/4, 35.7 seconds). Before retrying a sent style change, the editor verifies that the image still exists in the live Page. It preserves the original command and unrelated draft. The strengthened test counts requests and confirms no second style write after removal. Full rerun and independent acceptance remain open.

Local migration 0281 rerun. The long desktop Book scenario timed out at image removal after PDF. The rendered editor reported that another session was editing the layer. Added explicit checks for an active database lease and the acquire response before waiting for the unlink. Separately, PB-06 SQL in a rollback-only experiment mapped four template constructors, preserved neighboring text, handled duplicate placement, Undo and Redo, and retained exactly one active usage. No template migration deployed or acceptance claimed.

Both previously failing style retry cases passed in the full rerun. That run ended with 39 passes, one desktop timeout after PDF and two skipped CI probes. The focused Book scenario now checks lease availability, acquisition and the actual DELETE response with independent time limits. It passed on desktop and mobile in 1.1 minutes and observed zero active leases before removal on both. Original contention was not reproduced. The new full M01 run and full database suite are pending.

Local npm run test:db completed successfully with 116/116 in 1451.406 seconds plus WebSocket checks on the image recovery schema over ab48b051. The image lifecycle case confirms exact payload, ordinal, original asset retention and usage accounting across removal, restore, replay and revoked readership. The additional template experiment used a different database and was rolled back. Typecheck and targeted lint passed with the lease checks. Full M01 rerun, independent review and exact-source Quality remain pending.

Verified Quality #724 on a66f6cc7fb7cab9bb213ccedecefa6e2804940c6 and Quality #725 on ab48b051dc30cf5c13cc5853f3a3114689201fe0. The latter matches HEAD, origin/master and GitHub master before the 0281 commit. Recounted Knowns and checked 13 open M01 tasks.

Local 0281 passed lint, typecheck, build, 288 unit tests, 18 requirements, 116 PostgreSQL integration tests and WebSocket checks. Fresh authenticated M01 ran in 5.3 minutes with 20 desktop and 20 mobile passes and two CI-only probes skipped. Both browsers delivered 40/40 within two seconds (p95 226.22 and 223.73 ms). Both removal-style regressions and the post-PDF unlink passed. Neither device observed an active lease before unlink in this run. The initial desktop contention did not recur.

Migration 0282, Simple UI, route, service and their tests are separate work and excluded from the 0281 milestone. Independent review and exact-source CI for 0281 remain pending. No task closed or finding changed.
AC2 demonstrated locally for sticker, shape, text and image layers. AC3 and AC4 remain open for full coverage and independent acceptance.

Verified HEAD, origin/master and GitHub master at 37ab01fa52c877289d3185cc138cf9ff63ba3a19. Read back feat(m01), Stage 05.95, the Related mapping and all 22 paths, including both dated review logs. Quality #726 dispatched manually via ego-browser on this exact SHA and is running. The local image build passed 116 PostgreSQL tests, WebSocket checks, 288 unit tests, 18 requirements and 40 M01 cases. Two CI probes were skipped locally. Independent acceptance and final-source verification remain pending. The uncommitted Simple template work is outside this commit.

OS-ATPTAV. GitHub Actions [Quality #726](https://github.com/MinhQuun/OurSpace/actions/runs/50525849793) completed successfully on master at 37ab01fa52c877289d3185cc138cf9ff63ba3a19 via workflow_dispatch. The job passed PostgreSQL, Photobook privacy and responsive tests, Diary, Book sharing, authentication and cleanup. This covers image recovery through 0281. Local Simple template changes through 0284 will require their own run. No new independent approval. AC3–4 and all existing finding dispositions are unchanged.

OS-ATPTAV AC3 — rechecked the assertions against `7234373a227655bb63e678c741c4f323352237fa` and the 44 passing desktop/mobile M01 cases on 0286. `image-style.spec.ts` checks ambiguous appearance, image and deletion commands, stale peer edits, grant revocation between lease and Undo, and explicit recovery after target deletion while unrelated text survives. `canvas-copy.spec.ts` compares retried commands and verifies a single audit event. `photobook.spec.ts` checks layout, transform and state payloads with renewed leases, confirms pending layout discard preserves the other layer’s rotation draft and exercises crop and collaborative text Undo. This supports AC3 locally. AC4 still requires independent review and final Quality. No task or finding closed.

GitHub Actions [Quality #728](https://github.com/MinhQuun/OurSpace/actions/runs/50532713304) passed all 38 steps on the exact source `7234373a227655bb63e678c741c4f323352237fa` (workflow_dispatch on master). This includes PostgreSQL, the deliberate failure probe, Photobook, Diary, isolated restore, sharing and authentication. On this source `test_m01_element_lease_rechecks_session_expiry_after_lock_wait` and the two-session layout and transform retries passed. The index and dossier agree on 17 existing VERIFIED_FIXED findings. No status was changed. Current independent confirmation of REV-0034/0035/0036 is outstanding. No task was closed based solely on CI. Independent review of the integrated changes remains open for the 13 tasks in the checklist.

Independent read-only review on exact source 7234373a accepted the Undo scope. Confirmed AC1–3 plus AC4 across ambiguous retries, peer edits, deleted/stale targets, revocation and text/layout/transform/state/copy/image histories. Local 44-case desktop/mobile M01 suite and Quality #728 passed on the exact SHA. Remaining AC satisfied.
<!-- SECTION:NOTES:END -->

