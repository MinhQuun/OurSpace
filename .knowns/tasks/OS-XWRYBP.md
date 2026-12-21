---
id: OS-XWRYBP
title: Stage05.101 — complete Diary discovery reading sharing and lifecycle
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:28.239Z'
updatedAt: '2026-12-21T01:24:51.572Z'
completedAt: '2026-12-21T01:24:51.572Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 DI-01
  - M01 DI-03
  - AC-71
---
# Stage05.101 — complete Diary discovery reading sharing and lifecycle

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
DI01/03 §§4.6/5.16–5.18/9.2 require Timeline search/filter/sort, reading/detail view, authorized sharing, Archive/Trash/Restore and retained edit history. Current Timeline is owner-only paginated editing. Implement these flows using platform grants/lifecycle contracts, preserving Private defaults and snapshots. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 DI-01 lists and searches only readable entries, supports Event Date and creation ordering, server-side filters and stable pagination without revealing private titles, counts, previews or media.
- [x] #2 DI-03 supports reading and direct navigation with event and server dates, author, metadata and authorized media. Owner editing and Add to Photobook remain available with existing permissions. Unauthorized or revoked requests disclose no content.
- [x] #3 Only an owner can explicitly share a Published entry with the active partner, revoke it, archive, trash or restore it. Commands enforce confirmation, version, idempotency and active access. Restoring cannot revive prior grants. Use existing Trash Center lifecycle rules.
- [x] #4 Owners can inspect prior edit versions. Readers cannot inspect private history. Published edits and lifecycle changes preserve existing Photobook snapshots and stale edits return conflicts.
- [x] #5 Integration, service, HTTP and authenticated two-account desktop/mobile evidence validates allow and deny paths. Final Quality and independent review confirm the scope.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
OS-XWRYBP DI-01/03 §§4.3, 4.6, 5.16, 5.18, 7.1, 9.2 and AC-51/53/55/56/71. Keep the private editor and snapshot contracts. Add a reader projection with live account, active couple and resource checks before search, ordering, pagination, detail or any media. Filter by date range, title/body, mood, tag, author, lifecycle and visibility with Event Date or creation order and deterministic cursor. Show owner or partner, update and event dates, readable media and authorized links. Expose only Published entries with explicit active grants. Add confirmed owner actions to share or revoke, archive, trash and restore through the existing platform Trash Center, without restoring grants implicitly. Keep history private to the owner, protect it from stale retries and leave existing Photobook snapshots unchanged. Verify dual-account denial, stale versions, revocation, source independence and lifecycle on PostgreSQL, API and authenticated desktop/mobile. Check active module data contracts before exposing Place or M09 links. Do not invent cross-module data or a purge window.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Separate DI-01/03 feasibility check for OS-XWRYBP, outside the Simple editor file list. A transaction on the disposable local browser database rolled back after testing two synthetic accounts. The first attempt caught an outbox foreign key error. After placing the command receipt first, assertions passed for private search denial, active partner sharing, replay, date, mood, place and tag filters, owner history, stale writes, revocation, archive, Trash Center visibility and private restore. No schema or application change from this experiment persists. Starting DI-01/03 against approved M01. The repository has no Place, Trip or M09 feature provider yet. A Diary place label will be distinct from a verified external link.

OS-XWRYBP. A fresh database migrated and provisioned through 0285. test_m01_diary_timeline_sharing_history_and_lifecycle passed with owner and partner sessions. The test checks denial before sharing, confirmed sharing of Published entries, duplicate commands, stale writes, filtering, pagination, private history, revocation, archive, Trash Center visibility, restore without grant revival and current media visibility before and after grants. The two targeted service and HTTP suites passed 16 tests, including confirmation, cursor, authentication, cross-origin, request budget and no-store checks. These checks do not cover the pending Reader UI. No AC closed.

OS-XWRYBP. Build passed. The first browser run encountered the Next.js route announcer alongside the application alert. Scoped the assertion to the main landmark and reran the scenario. Both authenticated desktop and mobile passed (2/2, 9.9 seconds). Coverage includes direct-link denial, search, event and creation order, explicit cancellation, replay of one saved share after a dropped response, partner reading, forbidden partner archive, revocation, owner history, entry-specific snapshot navigation, Archive, Trash and Restore without restored sharing. The location field is a text label and does not assert a Place relationship. Full local checks, fresh full M01, independent review and Quality remain open.

OS-XWRYBP. Lint completed without warnings after moving the pending-read invalidation into a callback. Typecheck, production build, npm test (295 cases in 52 files), test:requirements (18) and repository history scan passed on local Diary changes. These results precede the expanded browser assertion for the original image and snapshot independence across source edits and Trash. Database, full M01 and independent review remain open.

OS-XWRYBP and OS-DP97R3. Expanded the authenticated media-only Diary case to open the live gallery, check decoded image pixels and verify a 200 image response. The test now edits the source through the Diary API and uses the real Trash command in place of direct fixture changes. Copied Book text and a separately edited Page survived. The partner could still read the authorized Book snapshot while the source Diary returned 404. Both desktop and mobile passed (2/2, 13.7 seconds) using synthetic image data. No task closed.

OS-XWRYBP. A fixture with an expired Diary and an attachment reproduced a media_usage_links_check violation because revocation omitted the responsible account. Migration 0286 pairs revoked_at with the authenticated Trash owner. The extended PostgreSQL test passed after the fix. It rejects premature removal, simulates expiry on test data only, removes the old entry and its private history, records the usage release and preserves M02 media and original data. No retention policy changed. Final database and browser gates will be counted separately from the 0285 runs.

The authenticated Playwright run on a fresh synthetic database through 0285 passed 22 desktop and 22 mobile scenarios with zero failures. Only the two deliberate CI failure propagation probes were skipped. Both sets of 40 samples were within two seconds (p95 215.22 ms and 221.80 ms). This covers Diary reading, media, permissions, independent snapshots and Photobook collaboration, including the two-session layout retry. The separate 0286 gate is pending.

A clean synthetic 0286 database passed all 44 authenticated M01 cases with zero failures. Only the two dedicated CI failure propagation probes were skipped locally. Playwright recorded 40/40 peer updates within two seconds on each project (p95 desktop 220.17 ms, mobile 225.33 ms). The two-session case rechecked layout retry after switching selection and transform draft retention and order (REV-0034/0036). The database log records success for the lease expiry wait regression (REV-0035) and the Diary lifecycle and expiry regression. Lint, typecheck, build, unit (295 across 52 files), requirements (18) and artifact tests (4) passed. The history scan flagged no secret and reported three existing reference binaries. These are local results on a working tree with unrelated changes excluded from the planned commit. Finding dispositions are unchanged.

`npm run test:m01:recovery` passed on the synthetic 0286 working tree. The drill checked 76 tables, 8 assets and 287 migration history entries, rejected corruption and replay and passed the desktop and mobile browser probes on the restored database. The generated fixture, backup and keys stay outside Git. Quality #727, which covers the earlier PB-06 commit only, has passed its Photobook, Diary and recovery steps. Its authentication stage was still running at this checkpoint.

Local 0286 evidence for AC1–4: the 42 M01 PostgreSQL cases all completed successfully, including test_m01_diary_timeline_sharing_history_and_lifecycle with the expiry assertion, the cursor and conflict checks and the snapshot regressions. The earlier full run started through 0285 passed 118/118 but predates the extended expiry assertion. On 0286, 16 service and HTTP cases and 44 browser cases passed, including authenticated owner and partner Diary scenarios on desktop/mobile. Place is a label only and history begins when 0285 is installed. AC5 remains open for final CI and independent review. The remainder of the 0286 integration run is pending.

The full synthetic PostgreSQL suite through 0286 passed 118/118 in 1364.904 s including the 42 M01 cases. Both WebSocket probes passed. Presence clears selection after disconnect or revoke, reconciles reconnects and keeps private Pages hidden. Collaboration persisted both updates, restored the connection and rejected revoked, stale, locked, deleted and oversized writes. Local lint, typecheck, build, unit (295), requirements (18), artifact (4), authenticated E2E (44, 2 CI probes skipped) and isolated recovery (2) passed. The previous verified GitHub master is `1b8f37b7da557b2c4feb42b5f4a75439bb397eea` with 38 successful Quality #727 steps. The Diary milestone includes OS-XWRYBP and the OS-DP97R3 snapshot regression. Knowns still lists 13 open tasks. No new independent approval or finding change.

Verified local HEAD, origin/master and GitHub master at `7234373a227655bb63e678c741c4f323352237fa`. Read back `feat(m01): read, share and restore Diary entries`, `Stage: 05.101` and `Related: M01 DI-01/03 / P0-M01-07 / AC-51/53/55/56/71 / OS-XWRYBP` against Docs/00 §D.1.2 and the recent log. All 27 paths matched the reviewed list, including five reports. The staged scan had no findings. Hashes of the eight unrelated files matched before and after push. The 118 database cases, 44 browser cases and two isolated restore cases are local evidence. Quality on this source and independent review remain pending.

Used ego-browser to dispatch [Quality #728](https://github.com/MinhQuun/OurSpace/actions/runs/50532713304) on master. The GitHub Actions API confirmed workflow_dispatch at `7234373a227655bb63e678c741c4f323352237fa`. The run was queued at first observation. It covers Diary through 0286, the extended snapshot test and the integrated Photobook source. No new review sign-off or task closure.

GitHub Actions [Quality #728](https://github.com/MinhQuun/OurSpace/actions/runs/50532713304) passed all 38 steps on the exact source `7234373a227655bb63e678c741c4f323352237fa` (workflow_dispatch on master). This includes PostgreSQL, the deliberate failure probe, Photobook, Diary, isolated restore, sharing and authentication. On this source `test_m01_element_lease_rechecks_session_expiry_after_lock_wait` and the two-session layout and transform retries passed. The index and dossier agree on 17 existing VERIFIED_FIXED findings. No status was changed. Current independent confirmation of REV-0034/0035/0036 is outstanding. No task was closed based solely on CI. Independent review of the integrated changes remains open for the 13 tasks in the checklist.

Independent read-only review on exact source 7234373a accepted Diary Timeline and lifecycle. Reviewed permission-before-filter/detail, current media ACL, partner grant and revoke, private owner history, Trash Center restore without grant resurrection, and 0286 expiry attribution. The 118-case PostgreSQL suite, 16 service/HTTP tests, 44 desktop/mobile E2E and Quality #728 passed. AC1–5 satisfied.
<!-- SECTION:NOTES:END -->

