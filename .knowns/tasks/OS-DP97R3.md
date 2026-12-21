---
id: OS-DP97R3
title: Stage05.102 — preview Diary snapshots and create destination Pages
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:30.806Z'
updatedAt: '2026-12-21T01:24:12.393Z'
completedAt: '2026-12-21T01:24:12.393Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 DI-04
  - AC-48
  - AC-54
  - AC-57
---
# Stage05.102 — preview Diary snapshots and create destination Pages

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
DI04 §5.19 §§7.4–7.5 requires insertion preview, actual destination audience confirmation and new-Page destination option. Current snapshot flow selects existing Page with generic confirmation. Extend workflow while preserving source independence, media consent and current ACL at commit. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Before confirmation, show the exact saved Diary content and chosen media plus every current reader of the chosen destination, including private Page overrides. Clear consent if the selection or audience changes.
- [x] #2 Insert into an editable existing Page or atomically create a new inherited Page. Recheck source, effective edit rights, audience, versions and M02 access. Reject changed authorization without an orphan Page or new grants.
- [x] #3 Protect source independence and provenance, return the destination, and ensure an exact retry after response loss creates no second Page, snapshot, element or media usage.
- [x] #4 Synthetic PostgreSQL, API and authenticated desktop/mobile tests cover owner and editor success, viewer and changed-audience denial, media consent, replay and independent edits/deletion. Independent review and exact-source Quality pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
DI-04, AC-48/54/55/57. Use a session-authorized snapshot preview read to project the actual owner and currently authorized readers of the specific Page (or inherited new Page), selected saved text and permitted M02 usages. Bind confirmation to source version, target Page or new-Page book version, media ids and audience. Recheck all at commit with resource locks and permission checks. Reuse create_photobook_page inside the same transaction for new Pages and the existing snapshot writer for provenance and media checks, with exact retry and rollback. Retire direct runtime access to the old unconfirmed API. In the Diary UI show content and destination audience before enabling confirmation. Clear confirmation on changed input or stale preview and offer opening the destination. Verify owner/editor allow, viewer deny, private Page isolation, grant change, inaccessible media, no orphan Page, no duplicate retry and source independence via PostgreSQL and authenticated desktop/mobile. Require independent review and final Quality before acceptance.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-19 — DI-04 begins on 683c6dbc after the PB-12 checkpoint. Isolated SQL experiment validated insertion into an existing Page and a new inherited Page, exact command replay and rejection of stale audience consent without creating an orphan. Full runtime, UI and media checks remain open.

DI-04 local worktree over `683c6dbc` (not included in #720). Added an authenticated no-store preview, actual Page audience, confirmation tied to saved content and media, and transactional existing/new Page insertion. A delayed response test discards a committed insertion response, then verifies one new Page and one provenance record after retry. The owner sees the changed reader count and has to reconfirm after a stale 409. Focused authenticated E2E passed 2/2, PostgreSQL 2/2, unit 280/280, requirements 18/18, lint, typecheck and production build passed. Corrected a fixture that tried to revoke an already revoked grant. Independent review and exact-source CI pending.

DI-04 on the local worktree over `7ebc8853`. The destination link now selects the returned Page from the authorized Book response. The Diary form and entry navigation cannot replace the active source while insertion is in flight. A browser edit through the destination Simple Editor persisted independently of the source. Changing and deleting the Diary left the edited copy intact. Retrying the lost response with an image produced exactly one new Page, one provenance record, one text element, one image and one active media usage. Authenticated desktop/mobile 2/2. SQL regression now also rejects stale Diary, Page and Book versions without a receipt or extra Page. Focused PostgreSQL 2/2 including owner, editor, viewer denial, media revocation, private Page and replay. Seeded 0279 to 0280 upgrade plus repeat succeeded (280 to 281 migration records). Lint, typecheck, unit 280/280, requirements 18/18 and build 111 pages passed. AC1–3 have local evidence. AC4 remains open for independent review and exact-source Quality.

Local DI-04 worktree over `2dc55afa`, fresh synthetic database through 0280. Full authenticated M01 E2E passed 38 (19 desktop, 19 mobile) with two opt-in failure probes skipped. AC-40 p95 110.90 ms desktop and 214.76 ms mobile, 40/40 under two seconds each. The Reader mobile zoom regression, collaboration and layout retry, Draft and Published access, PDF, Diary consent, independent editing, revoked access and exact replay scenarios passed. Lint, typecheck, build, 280 unit tests, 18 requirements, two focused PostgreSQL tests and seeded upgrade plus repeat passed locally. Quality #722 is on the preceding Reader commit. DI-04 AC4 still needs independent review and its own CI.

Verified `a11ec89271714f9fd5a7467a9e407e412d2dc881` on both local master and GitHub after a fast-forward push. The stored subject `feat(m01): confirm Diary snapshots and open the destination Page`, `Stage: 05.102`, `Related: M01 DI-04 / P0-M01-07 / AC-48/54/55/57 / OS-DP97R3` and 22 paths including the five reports were verified before push. [Quality #723](https://github.com/MinhQuun/OurSpace/actions/runs/50495255882) was dispatched on that SHA and is pending behind the Reader run #722. No independent review or task closure yet.

Quality #722 passed on Reader 2dc55afa28527d724a167272a4053923b90920a8 (run 50494964038, job 155805616926). Quality #723 is running on Diary a11ec89271714f9fd5a7467a9e407e412d2dc881 (run 50495255882). Independent acceptance is pending. No finding or task closed.

Verified HEAD, origin/master and GitHub master at a66f6cc7fb7cab9bb213ccedecefa6e2804940c6. Checked the fix(m01) subject, Stage 05.90, Related mappings and all 17 committed paths including five reports. Role checks 6/6, authenticated M01 38 passed, two CI-only skips. Quality #724 dispatched manually for that SHA and queued. Quality #723 is running on a11ec892. Local npm run test:db completed on the DI-04 schema through 0280 with 116/116 in 1250.351 seconds and successful WebSocket checks. Independent review is pending. No finding or task closed.

Quality #723 passed on a11ec89271714f9fd5a7467a9e407e412d2dc881, including PostgreSQL, M01 authenticated browser checks and recovery. Quality #724 is running on a66f6cc7fb7cab9bb213ccedecefa6e2804940c6. Quality #725 dispatched on master via ego-browser, pending on ab48b051dc30cf5c13cc5853f3a3114689201fe0. Local 0281 is excluded from these runs. No finding or task closed.

OS-XWRYBP and OS-DP97R3. Expanded the authenticated media-only Diary case to open the live gallery, check decoded image pixels and verify a 200 image response. The test now edits the source through the Diary API and uses the real Trash command in place of direct fixture changes. Copied Book text and a separately edited Page survived. The partner could still read the authorized Book snapshot while the source Diary returned 404. Both desktop and mobile passed (2/2, 13.7 seconds) using synthetic image data. No task closed.

Independent read-only review on exact source 7234373a accepted Diary snapshot destination and audience scope. Reviewed current audience/media authorization, stable source versions, replay, deletion-independent Page content and authenticated owner/partner cases. PostgreSQL, 44 desktop/mobile E2E and Quality #728 passed. Remaining AC satisfied.
<!-- SECTION:NOTES:END -->

